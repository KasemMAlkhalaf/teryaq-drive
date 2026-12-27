import json

from django.conf import settings
from django.db.models import Prefetch
from django.http import JsonResponse
from django.utils.decorators import method_decorator
from django.views.decorators.csrf import csrf_exempt
from PIL import Image, UnidentifiedImageError
from rest_framework import permissions, status
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from . import bank, rentals
from .models import Car, DamageReport, Photo, Rental, Tariff
from .rentals import RentalError

ALLOWED_IMAGE = {'JPEG', 'PNG', 'WEBP'}


def _float(v):
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return f if f == f else None  # NaN


def _err(e: RentalError):
    return Response({'detail': str(e)}, status=e.status)


def check_image(f):
    """A real picture under the size limit, or an Arabic error."""
    if f is None:
        return 'اختار صورة.'
    if f.size > settings.MAX_PHOTO_MB * 1024 * 1024:
        return f'الصورة أكبر من {settings.MAX_PHOTO_MB} ميغا.'
    try:
        with Image.open(f) as im:
            fmt = im.format
            im.verify()
    except (UnidentifiedImageError, OSError, ValueError):
        return 'هالملف مو صورة.'
    f.seek(0)
    if fmt not in ALLOWED_IMAGE:
        return 'الصورة لازم تكون JPG أو PNG.'
    return None


def rental_json(r, request=None):
    b = rentals.bill(r)
    if not r.is_open:  # the stored bill is the one that was charged
        b.update(reserve_cost=r.reserve_cost, drive_cost=r.drive_cost, wait_cost=r.wait_cost, total=r.total)

    def url(p):
        u = p.image.url
        return request.build_absolute_uri(u) if request else u

    photos = {'before': {}, 'after': {}}
    for p in r.photos.all():
        photos[p.phase][p.side] = url(p)
    return {
        'id': r.id, 'code': r.code, 'status': r.status, 'status_label': r.get_status_display(),
        'mode': r.mode or None, 'car': r.car.as_json(),
        'prices': {'drive_per_min': r.drive_per_min, 'wait_per_min': r.wait_per_min,
                   'reserve_per_min': r.reserve_per_min, 'free_reserve_minutes': r.free_reserve_minutes},
        'reserved_at': r.reserved_at, 'started_at': r.started_at, 'ended_at': r.ended_at,
        'reserve_deadline': rentals.reserve_deadline(r) if r.status == Rental.Status.RESERVED else None,
        'distance_km': round(r.distance_km, 2), 'bill': b,
        'photos': photos,
        'damages': [{'phase': d.phase, 'note': d.note, 'created_at': d.created_at} for d in r.damages.all()],
        'cancel_reason': r.cancel_reason or None,
        'payment': {'status': r.payment_status, 'status_label': r.get_payment_status_display(),
                    'link': rentals.pay_link(r), 'intent': r.payment_intent or None, 'paid_at': r.paid_at},
        'start': [r.start_lat, r.start_lng] if r.start_lat is not None else None,
        'end': [r.end_lat, r.end_lng] if r.end_lat is not None else None,
    }


def _rental_qs():
    return Rental.objects.select_related('car', 'car__tariff').prefetch_related(
        'segments', 'photos', Prefetch('damages', queryset=DamageReport.objects.order_by('created_at')))


class CarsView(APIView):
    """Cars you can take now. `?lat=&lng=` sorts them by distance."""
    permission_classes = [permissions.AllowAny]

    def get(self, request):
        rentals.expire_stale()
        lat, lng = _float(request.GET.get('lat')), _float(request.GET.get('lng'))
        near = (lat, lng) if lat is not None and lng is not None else None
        cars = [c for c in Car.objects.select_related('tariff').filter(status=Car.Status.AVAILABLE) if c.rentable]
        data = [c.as_json(near) for c in cars]
        if near:
            data.sort(key=lambda c: c['distance_m'])
        return Response({'cars': data, 'tariffs': [t.as_json() for t in Tariff.objects.all()]})


class CarView(APIView):
    permission_classes = [permissions.AllowAny]

    def get(self, request, pk):
        car = Car.objects.select_related('tariff').filter(pk=pk).first()
        if car is None:
            return Response({'detail': 'ما لقينا هالسيارة.'}, status=404)
        return Response(car.as_json())


class CurrentView(APIView):
    """The open rental (if any) and an unpaid one blocking new rentals."""

    def get(self, request):
        rentals.expire_stale()
        r = _rental_qs().filter(user=request.user, status__in=['reserved', 'active']).first()
        unpaid = _rental_qs().filter(user=request.user, payment_status=Rental.Payment.PENDING).first()
        return Response({'rental': rental_json(r, request) if r else None,
                         'unpaid': rental_json(unpaid, request) if unpaid else None})


class RentalsView(APIView):
    def get(self, request):
        qs = _rental_qs().filter(user=request.user).exclude(status__in=['reserved', 'active'])[:50]
        return Response({'results': [rental_json(r, request) for r in qs]})

    def post(self, request):
        rentals.expire_stale()
        try:
            r = rentals.reserve(request.user, request.data.get('car'))
        except RentalError as e:
            return _err(e)
        return Response(rental_json(_rental_qs().get(pk=r.pk), request), status=201)


class RentalView(APIView):
    def get(self, request, pk):
        rentals.expire_stale()
        r = _rental_qs().filter(pk=pk, user=request.user).first()
        if r is None:
            return Response({'detail': 'ما لقينا هالرحلة.'}, status=404)
        return Response(rental_json(r, request))


class RentalActionView(APIView):
    """POST rentals/{id}/{cancel|start|mode|finish|damage|pay|honk}."""

    def post(self, request, pk, what):
        d = request.data
        lat, lng = _float(d.get('lat')), _float(d.get('lng'))
        try:
            if what == 'cancel':
                rentals.cancel(request.user, pk)
            elif what == 'start':
                rentals.start(request.user, pk, lat, lng)
            elif what == 'mode':
                rentals.set_mode(request.user, pk, d.get('mode'))
            elif what == 'finish':
                rentals.finish(request.user, pk, lat, lng)
            elif what == 'damage':
                rentals.add_damage(request.user, pk, d.get('phase') or 'before', d.get('note'))
            elif what == 'pay':
                rentals.retry_payment(request.user, pk)
            elif what == 'honk':
                r = Rental.objects.filter(pk=pk, user=request.user, status__in=['reserved', 'active']).first()
                if r is None:
                    raise RentalError('ما لقينا رحلة مفتوحة.', 404)
                return Response({'detail': 'زمّرت السيارة وضوّت الفلاشات.'})
            else:
                return Response({'detail': 'أمر مو معروف.'}, status=404)
        except RentalError as e:
            return _err(e)
        return Response(rental_json(_rental_qs().get(pk=pk), request))


class PhotoView(APIView):
    """POST multipart: phase (before|after), side (front|back|left|right), image."""

    def post(self, request, pk):
        f = request.FILES.get('image')
        problem = check_image(f)
        if problem:
            return Response({'detail': problem}, status=400)
        try:
            rentals.add_photo(request.user, pk, request.data.get('phase'), request.data.get('side'), f)
        except RentalError as e:
            return _err(e)
        return Response(rental_json(_rental_qs().get(pk=pk), request), status=201)


class TelemetryView(APIView):
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'telemetry'

    def post(self, request, pk):
        lat, lng = _float(request.data.get('lat')), _float(request.data.get('lng'))
        if lat is None or lng is None:
            return Response({'detail': 'الموقع ناقص.'}, status=400)
        try:
            r = rentals.ping(request.user, pk, lat, lng)
        except RentalError as e:
            return _err(e)
        car = Car.objects.get(pk=r.car_id)
        return Response({'distance_km': round(r.distance_km, 2), 'level': round(car.level),
                         'range_km': car.range_km, 'bill': rentals.bill(r)})


@method_decorator(csrf_exempt, name='dispatch')
class BankWebhookView(APIView):
    """Teryaq Bank tells us a payment changed. Signed with the shared secret."""
    permission_classes = [permissions.AllowAny]
    authentication_classes = []

    def post(self, request):
        body = request.body
        if not bank.verify_signature(request.headers.get('Teryaq-Signature'), body,
                                     settings.TERYAQ_BANK_WEBHOOK_SECRET):
            return JsonResponse({'detail': 'bad signature'}, status=400)
        try:
            event = json.loads(body)
            data = event.get('data') or {}
            if event.get('type') == 'payment.succeeded':
                rentals.apply_bank_status(data.get('id'), 'succeeded')
        except (ValueError, AttributeError):
            return JsonResponse({'detail': 'bad body'}, status=400)
        return JsonResponse({'ok': True})


class LicenseView(APIView):
    """GET my licence; POST multipart number, expiry (YYYY-MM-DD), photo."""

    def get(self, request):
        return Response(request.user.license_json())

    def post(self, request):
        from datetime import date

        from django.utils import timezone
        u = request.user
        number = str(request.data.get('number', '')).strip()
        if len(number) < 4:
            return Response({'number': ['اكتب رقم الرخصة.']}, status=400)
        expiry = None
        if request.data.get('expiry'):
            try:
                expiry = date.fromisoformat(str(request.data['expiry']))
            except ValueError:
                return Response({'expiry': ['التاريخ غلط.']}, status=400)
            if expiry < timezone.localdate():
                return Response({'expiry': ['الرخصة منتهية.']}, status=400)
        f = request.FILES.get('photo')
        if f is None and not u.license_photo:
            return Response({'photo': ['صوّر الرخصة.']}, status=400)
        if f is not None:
            problem = check_image(f)
            if problem:
                return Response({'photo': [problem]}, status=400)
            if u.license_photo:
                u.license_photo.delete(save=False)
            u.license_photo = f
        u.license_number, u.license_expiry, u.license_note = number[:40], expiry, ''
        u.license_status = u.License.APPROVED if settings.DRIVE_DEMO else u.License.PENDING
        u.save()
        return Response(u.license_json(), status=status.HTTP_201_CREATED)
