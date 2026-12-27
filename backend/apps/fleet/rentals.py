"""The rental lifecycle. Every change runs in a transaction; the database's
unique constraints stop two people taking one car or one person two cars.

Errors raise RentalError with an Arabic message for the app."""
import math
import uuid
from datetime import timedelta

from django.conf import settings
from django.db import IntegrityError, transaction
from django.utils import timezone

from . import bank
from .models import Car, DamageReport, Photo, Rental, Segment, distance_m

SIDES = [s for s, _ in Photo.Side.choices]


class RentalError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


# ---------------------------------------------------------------- billing

GRACE_SECONDS = 5


def _minutes(seconds):
    """Every started minute counts, after a few seconds of grace."""
    return math.ceil((seconds - GRACE_SECONDS) / 60) if seconds > GRACE_SECONDS else 0


def bill(rental, at=None):
    """What the rental costs so far (or in total once it ended)."""
    at = at or rental.ended_at or timezone.now()
    reserve_end = rental.started_at or rental.ended_at or at
    reserve_s = max(0, (reserve_end - rental.reserved_at).total_seconds())
    free_s = rental.free_reserve_minutes * 60
    paid_reserve_min = _minutes(reserve_s - free_s)
    secs = {'drive': 0.0, 'wait': 0.0}
    for seg in rental.segments.all():
        end = seg.ended_at or at
        secs[seg.mode] += max(0, (end - seg.started_at).total_seconds())
    drive_min, wait_min = _minutes(secs['drive']), _minutes(secs['wait'])
    out = {
        'reserve_minutes': _minutes(reserve_s), 'free_reserve_minutes': rental.free_reserve_minutes,
        'paid_reserve_minutes': paid_reserve_min, 'drive_minutes': drive_min, 'wait_minutes': wait_min,
        'reserve_cost': paid_reserve_min * rental.reserve_per_min,
        'drive_cost': drive_min * rental.drive_per_min,
        'wait_cost': wait_min * rental.wait_per_min,
        'free_left_seconds': int(max(0, free_s - reserve_s)) if rental.status == Rental.Status.RESERVED else 0,
    }
    out['total'] = out['reserve_cost'] + out['drive_cost'] + out['wait_cost']
    return out


def reserve_deadline(rental):
    return rental.reserved_at + timedelta(
        minutes=rental.free_reserve_minutes + settings.DRIVE_PAID_RESERVE_MINUTES)


# ---------------------------------------------------------------- helpers

def _lock_rental(rental_id, user=None):
    qs = Rental.objects.select_for_update().select_related('car')
    if user is not None:
        qs = qs.filter(user=user)
    r = qs.filter(pk=rental_id).first()
    if r is None:
        raise RentalError('ما لقينا هالرحلة.', 404)
    return r


def _close_segment(rental, at):
    Segment.objects.filter(rental=rental, ended_at__isnull=True).update(ended_at=at)


def unpaid(user):
    return Rental.objects.filter(user=user, payment_status=Rental.Payment.PENDING).first()


def expire_stale():
    """Reservations nobody picked up in time are cancelled, with the paid minutes charged."""
    limit = timezone.now() - timedelta(minutes=settings.DRIVE_FREE_RESERVE_MINUTES + settings.DRIVE_PAID_RESERVE_MINUTES)
    for rid in Rental.objects.filter(status=Rental.Status.RESERVED, reserved_at__lt=limit).values_list('id', flat=True):
        with transaction.atomic():
            r = Rental.objects.select_for_update().select_related('car').get(pk=rid)
            if r.status != Rental.Status.RESERVED or r.reserved_at >= limit:
                continue
            _end_reservation(r, 'خلص وقت الحجز وما انفتحت السيارة.', at=reserve_deadline(r))
        charge(rid)


def _end_reservation(r, reason, at=None):
    at = at or timezone.now()
    r.status, r.ended_at, r.cancel_reason = Rental.Status.CANCELLED, at, reason[:120]
    b = bill(r, at)
    r.reserve_cost, r.total = b['reserve_cost'], b['reserve_cost']
    r.save()
    Car.objects.filter(pk=r.car_id, status=Car.Status.RESERVED).update(status=Car.Status.AVAILABLE)


# ---------------------------------------------------------------- lifecycle

def reserve(user, car_id):
    if not user.can_drive:
        raise RentalError('لازم رخصة قيادة مقبولة قبل ما تحجز. ارفعها من حسابك.', 403)
    if unpaid(user):
        raise RentalError('عندك رحلة ما ندفعت. ادفعها أول قبل ما تحجز سيارة جديدة.', 402)
    try:
        with transaction.atomic():
            car = Car.objects.select_for_update().select_related('tariff').filter(pk=car_id).first()
            if car is None:
                raise RentalError('ما لقينا هالسيارة.', 404)
            if not car.rentable:
                raise RentalError('هالسيارة ما عادت متاحة. اختار غيرها.', 409)
            t = car.tariff
            rental = Rental.objects.create(
                user=user, car=car, drive_per_min=t.drive_per_min, wait_per_min=t.wait_per_min,
                reserve_per_min=t.reserve_per_min, free_reserve_minutes=settings.DRIVE_FREE_RESERVE_MINUTES)
            car.status = Car.Status.RESERVED
            car.save(update_fields=['status', 'updated_at'])
    except IntegrityError:
        if Rental.objects.filter(user=user, status__in=['reserved', 'active']).exists():
            raise RentalError('عندك سيارة محجوزة أو رحلة شغّالة.', 409)
        raise RentalError('حدا تاني سبقك عهالسيارة. اختار غيرها.', 409)
    return rental


def cancel(user, rental_id):
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if r.status != Rental.Status.RESERVED:
            raise RentalError('بتقدر تلغي الحجز بس قبل ما تبلّش الرحلة.', 409)
        _end_reservation(r, 'ألغاه الزبون.')
    return charge(r.id)  # outside the transaction: it may call the bank


def add_photo(user, rental_id, phase, side, image):
    if side not in SIDES or phase not in (Photo.Phase.BEFORE, Photo.Phase.AFTER):
        raise RentalError('جهة الصورة غلط.')
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if phase == Photo.Phase.BEFORE and r.status != Rental.Status.RESERVED:
            raise RentalError('صور ما قبل الرحلة بتنعمل وقت الحجز بس.', 409)
        if phase == Photo.Phase.AFTER and r.status != Rental.Status.ACTIVE:
            raise RentalError('صور نهاية الرحلة بتنعمل والرحلة شغّالة.', 409)
        old = Photo.objects.filter(rental=r, phase=phase, side=side).first()
        if old:
            old.image.delete(save=False)
            old.delete()
        return Photo.objects.create(rental=r, phase=phase, side=side, image=image)


def add_damage(user, rental_id, phase, note):
    note = (note or '').strip()
    if len(note) < 3:
        raise RentalError('اكتب شو لاحظت.')
    r = Rental.objects.filter(pk=rental_id, user=user).first()
    if r is None or not r.is_open:
        raise RentalError('ما لقينا رحلة مفتوحة.', 404)
    return DamageReport.objects.create(rental=r, phase=phase, note=note[:300])


def _missing(r, phase):
    have = set(r.photos.filter(phase=phase).values_list('side', flat=True))
    return [s for s in SIDES if s not in have]


def start(user, rental_id, lat=None, lng=None):
    """Photos done: unlock the car, start the engine and start counting."""
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if r.status != Rental.Status.RESERVED:
            raise RentalError('هالرحلة مو بمرحلة الحجز.', 409)
        expired = timezone.now() > reserve_deadline(r)
        if expired:
            _end_reservation(r, 'خلص وقت الحجز وما انفتحت السيارة.', at=reserve_deadline(r))
        else:
            if _missing(r, Photo.Phase.BEFORE):
                raise RentalError('صوّر السيارة من الجهات الأربعة قبل ما تشغّلها.', 409)
            radius = settings.DRIVE_UNLOCK_RADIUS_M
            if radius:
                if lat is None or lng is None:
                    raise RentalError('شغّل الموقع لنتأكد إنك جنب السيارة.', 409)
                if distance_m(lat, lng, r.car.lat, r.car.lng) > radius:
                    raise RentalError(f'لازم تكون جنب السيارة (أقل من {radius} متر) لتفتحها.', 409)
            _begin(r)
    if expired:
        charge(r.id)
        raise RentalError('خلص وقت الحجز. احجز من جديد.', 409)
    return r


def _begin(r):
    now = timezone.now()
    b = bill(r, now)
    r.status, r.mode, r.started_at = Rental.Status.ACTIVE, Rental.Mode.DRIVE, now
    r.reserve_cost = b['reserve_cost']
    r.start_lat, r.start_lng = r.car.lat, r.car.lng
    r.last_lat, r.last_lng, r.last_ping_at = r.car.lat, r.car.lng, now
    r.save()
    Segment.objects.create(rental=r, mode=Rental.Mode.DRIVE, started_at=now)
    car = r.car
    car.status, car.locked, car.engine_on, car.address = Car.Status.IN_USE, False, True, ''
    car.save(update_fields=['status', 'locked', 'engine_on', 'address', 'updated_at'])


def set_mode(user, rental_id, mode):
    if mode not in (Rental.Mode.DRIVE, Rental.Mode.WAIT):
        raise RentalError('الوضع غلط.')
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if r.status != Rental.Status.ACTIVE:
            raise RentalError('الرحلة مو شغّالة.', 409)
        if r.mode != mode:
            now = timezone.now()
            _close_segment(r, now)
            Segment.objects.create(rental=r, mode=mode, started_at=now)
            r.mode = mode
            r.save(update_fields=['mode'])
            driving = mode == Rental.Mode.DRIVE
            Car.objects.filter(pk=r.car_id).update(locked=not driving, engine_on=driving, updated_at=now)
    return r


def ping(user, rental_id, lat, lng):
    """The phone's position while driving: moves the car on the map, adds the
    distance and uses fuel or charge. Jumps that no car could make are ignored."""
    if not (-90 <= lat <= 90 and -180 <= lng <= 180):
        raise RentalError('الموقع غلط.')
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if r.status != Rental.Status.ACTIVE:
            raise RentalError('الرحلة مو شغّالة.', 409)
        now = timezone.now()
        car = Car.objects.select_for_update().get(pk=r.car_id)
        if r.last_lat is not None:
            d = distance_m(r.last_lat, r.last_lng, lat, lng)
            dt = max(1.0, (now - (r.last_ping_at or now)).total_seconds())
            if d < 5:  # GPS noise while standing
                return r
            if d / dt > 70 or d > 5000:  # >250 km/h or a big jump: don't count it, just follow
                d = 0
            if d and r.mode == Rental.Mode.DRIVE:
                km = d / 1000
                r.distance_km += km
                car.odometer_km += km
                car.level = max(0.0, car.level - km / car.full_range_km * 100)
        r.last_lat, r.last_lng, r.last_ping_at = lat, lng, now
        r.save(update_fields=['distance_km', 'last_lat', 'last_lng', 'last_ping_at'])
        car.lat, car.lng = lat, lng
        car.save(update_fields=['lat', 'lng', 'odometer_km', 'level', 'updated_at'])
    return r


def finish(user, rental_id, lat=None, lng=None):
    with transaction.atomic():
        r = _lock_rental(rental_id, user)
        if r.status != Rental.Status.ACTIVE:
            raise RentalError('الرحلة مو شغّالة.', 409)
        if _missing(r, Photo.Phase.AFTER):
            raise RentalError('صوّر السيارة من الجهات الأربعة بعد ما تصفّها.', 409)
        now = timezone.now()
        _close_segment(r, now)
        car = Car.objects.select_for_update().get(pk=r.car_id)
        if lat is not None and lng is not None:
            car.lat, car.lng = lat, lng
        r.status, r.ended_at, r.mode = Rental.Status.FINISHED, now, ''
        r.end_lat, r.end_lng = car.lat, car.lng
        b = bill(r, now)
        r.reserve_cost, r.drive_cost, r.wait_cost, r.total = b['reserve_cost'], b['drive_cost'], b['wait_cost'], b['total']
        r.save()
        car.status = Car.Status.AVAILABLE if car.level >= settings.DRIVE_MIN_LEVEL else Car.Status.SERVICE
        car.locked, car.engine_on = True, False
        car.save()
    return charge(r.id)  # outside the transaction: it may call the bank


# ---------------------------------------------------------------- payment

def charge(rental_id):
    """Ask the bank for a payment request for an ended rental. Safe to call
    again: the same idempotency key returns the same request."""
    r = Rental.objects.get(pk=rental_id)
    if r.is_open or r.payment_status == Rental.Payment.PAID:
        return r
    if r.total == 0:
        if r.payment_status != Rental.Payment.NONE:
            Rental.objects.filter(pk=r.pk).update(payment_status=Rental.Payment.NONE)
        return r
    if settings.TERYAQ_BANK_FAKE:
        r.payment_status, r.paid_at = Rental.Payment.PAID, timezone.now()
        r.save(update_fields=['payment_status', 'paid_at'])
        return r
    r.payment_status = Rental.Payment.PENDING
    r.save(update_fields=['payment_status'])
    try:
        data = bank.create_payment(
            amount=r.total, reference=f'drive-{r.code}', idempotency_key=str(r.payment_key),
            description=f'ترياق درايف · {r.car.make} {r.car.model} · رحلة {r.code}',
            metadata={'rental': r.code})
    except bank.BankError:
        return r  # stays pending without a request; the app can try again
    r.payment_intent = data['id']
    r.save(update_fields=['payment_intent'])
    if data.get('status') == 'succeeded':
        apply_bank_status(data['id'], 'succeeded')
    return Rental.objects.get(pk=r.pk)


def retry_payment(user, rental_id):
    """A new request after the old one expired or the bank was down."""
    r = Rental.objects.filter(pk=rental_id, user=user).first()
    if r is None:
        raise RentalError('ما لقينا هالرحلة.', 404)
    if r.payment_status != Rental.Payment.PENDING:
        return r
    if r.payment_intent and not settings.TERYAQ_BANK_FAKE:
        try:
            data = bank.get_payment(r.payment_intent)
        except bank.BankError as e:
            raise RentalError(str(e), 503)
        if data.get('status') == 'succeeded':
            return apply_bank_status(r.payment_intent, 'succeeded')
        if data.get('status') == 'requires_payment':
            return r
        Rental.objects.filter(pk=r.pk).update(payment_intent='', payment_key=uuid.uuid4())
    r = charge(r.id)
    if r.payment_status == Rental.Payment.PENDING and not r.payment_intent:
        raise RentalError('ما قدرنا نوصل لترياق بنك. جرّب بعد شوي.', 503)
    return r


def apply_bank_status(intent_id, status):
    """What the bank says about a payment (webhook or polling). Idempotent."""
    with transaction.atomic():
        r = Rental.objects.select_for_update().filter(payment_intent=intent_id).first()
        if r is None:
            return None
        if status == 'succeeded' and r.payment_status != Rental.Payment.PAID:
            r.payment_status, r.paid_at = Rental.Payment.PAID, timezone.now()
            r.save(update_fields=['payment_status', 'paid_at'])
    return r


def pay_link(r):
    if r.payment_status != Rental.Payment.PENDING or not r.payment_intent:
        return None
    return settings.TERYAQ_BANK_PAY_LINK.format(id=r.payment_intent)
