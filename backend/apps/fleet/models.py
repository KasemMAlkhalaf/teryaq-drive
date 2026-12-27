"""Cars parked in the street, the tariffs they are rented at, and rentals.

A rental goes reserved -> active -> finished (or cancelled). While active it
is either driving or waiting (parked, cheaper); each stretch is a Segment, so
the bill is the sum of seconds per kind times that kind's price.
"""
import math
import secrets
import uuid

from django.conf import settings
from django.db import models
from django.utils import timezone


class Tariff(models.Model):
    """Prices per minute, in Syrian pounds."""

    name = models.CharField('الاسم', max_length=40, unique=True)
    drive_per_min = models.PositiveIntegerField('سعر دقيقة القيادة')
    wait_per_min = models.PositiveIntegerField('سعر دقيقة الانتظار')
    reserve_per_min = models.PositiveIntegerField('سعر دقيقة الحجز بعد الوقت المجاني')
    sort = models.PositiveSmallIntegerField('الترتيب', default=0)

    class Meta:
        ordering = ('sort', 'id')
        verbose_name = 'تعرفة'
        verbose_name_plural = 'التعرفات'

    def __str__(self):
        return self.name

    def as_json(self):
        return {'id': self.id, 'name': self.name, 'drive_per_min': self.drive_per_min,
                'wait_per_min': self.wait_per_min, 'reserve_per_min': self.reserve_per_min,
                'free_reserve_minutes': settings.DRIVE_FREE_RESERVE_MINUTES}


class Car(models.Model):
    class Energy(models.TextChoices):
        PETROL = 'petrol', 'بنزين'
        ELECTRIC = 'electric', 'كهربا'

    class Status(models.TextChoices):
        AVAILABLE = 'available', 'متاحة'
        RESERVED = 'reserved', 'محجوزة'
        IN_USE = 'in_use', 'برحلة'
        SERVICE = 'service', 'بالصيانة'

    plate = models.CharField('النمرة', max_length=20, unique=True)
    make = models.CharField('الشركة', max_length=40)
    model = models.CharField('الموديل', max_length=40)
    year = models.PositiveSmallIntegerField('سنة الصنع')
    color_name = models.CharField('اللون', max_length=20)
    color_hex = models.CharField('كود اللون', max_length=7, default='#888888')
    seats = models.PositiveSmallIntegerField('عدد المقاعد', default=5)
    energy = models.CharField('الطاقة', max_length=10, choices=Energy.choices, default=Energy.PETROL)
    full_range_km = models.PositiveIntegerField('المسافة بخزان أو بطارية كاملة (كم)', default=450)
    level = models.FloatField('الطاقة الحالية %', default=100)
    tariff = models.ForeignKey(Tariff, on_delete=models.PROTECT, related_name='cars', verbose_name='التعرفة')
    lat = models.FloatField('خط العرض')
    lng = models.FloatField('خط الطول')
    address = models.CharField('وين صافة', max_length=120, blank=True)
    status = models.CharField('الحالة', max_length=10, choices=Status.choices, default=Status.AVAILABLE)
    locked = models.BooleanField('مقفولة', default=True)
    engine_on = models.BooleanField('المحرك شغّال', default=False)
    odometer_km = models.FloatField('العداد (كم)', default=0)
    updated_at = models.DateTimeField('آخر تحديث', auto_now=True)

    class Meta:
        ordering = ('id',)
        verbose_name = 'سيارة'
        verbose_name_plural = 'السيارات'

    def __str__(self):
        return f'{self.make} {self.model} · {self.plate}'

    @property
    def range_km(self):
        return int(self.full_range_km * max(self.level, 0) / 100)

    @property
    def rentable(self):
        return self.status == self.Status.AVAILABLE and self.level >= settings.DRIVE_MIN_LEVEL

    def as_json(self, near=None):
        d = {
            'id': self.id, 'plate': self.plate, 'make': self.make, 'model': self.model, 'year': self.year,
            'color_name': self.color_name, 'color_hex': self.color_hex, 'seats': self.seats,
            'energy': self.energy, 'energy_label': self.get_energy_display(),
            'level': round(self.level), 'range_km': self.range_km,
            'lat': self.lat, 'lng': self.lng, 'address': self.address,
            'status': self.status, 'locked': self.locked, 'engine_on': self.engine_on,
            'tariff': self.tariff.as_json(),
        }
        if near:
            d['distance_m'] = int(distance_m(near[0], near[1], self.lat, self.lng))
        return d


def distance_m(lat1, lng1, lat2, lng2):
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


class Rental(models.Model):
    class Status(models.TextChoices):
        RESERVED = 'reserved', 'محجوزة'
        ACTIVE = 'active', 'برحلة'
        FINISHED = 'finished', 'خلصت'
        CANCELLED = 'cancelled', 'انلغت'

    class Mode(models.TextChoices):
        DRIVE = 'drive', 'قيادة'
        WAIT = 'wait', 'انتظار'

    class Payment(models.TextChoices):
        NONE = 'none', 'ما في دفع'
        PENDING = 'pending', 'بانتظار الدفع'
        PAID = 'paid', 'مدفوعة'

    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.PROTECT, related_name='rentals',
                             verbose_name='الزبون')
    car = models.ForeignKey(Car, on_delete=models.PROTECT, related_name='rentals', verbose_name='السيارة')
    status = models.CharField('الحالة', max_length=10, choices=Status.choices, default=Status.RESERVED)
    mode = models.CharField('الوضع', max_length=10, choices=Mode.choices, blank=True)
    # Prices are copied when the car is reserved, so a tariff change never changes a running trip.
    drive_per_min = models.PositiveIntegerField('سعر القيادة')
    wait_per_min = models.PositiveIntegerField('سعر الانتظار')
    reserve_per_min = models.PositiveIntegerField('سعر الحجز')
    free_reserve_minutes = models.PositiveSmallIntegerField('الحجز المجاني (دقيقة)')
    reserved_at = models.DateTimeField('وقت الحجز', default=timezone.now)
    started_at = models.DateTimeField('بداية الرحلة', null=True, blank=True)
    ended_at = models.DateTimeField('نهاية الرحلة', null=True, blank=True)
    start_lat = models.FloatField(null=True, blank=True)
    start_lng = models.FloatField(null=True, blank=True)
    end_lat = models.FloatField(null=True, blank=True)
    end_lng = models.FloatField(null=True, blank=True)
    distance_km = models.FloatField('المسافة (كم)', default=0)
    last_lat = models.FloatField(null=True, blank=True)
    last_lng = models.FloatField(null=True, blank=True)
    last_ping_at = models.DateTimeField(null=True, blank=True)
    # Final bill, fixed when the rental ends (in pounds).
    reserve_cost = models.PositiveIntegerField('كلفة الحجز', default=0)
    drive_cost = models.PositiveIntegerField('كلفة القيادة', default=0)
    wait_cost = models.PositiveIntegerField('كلفة الانتظار', default=0)
    total = models.PositiveIntegerField('المجموع', default=0)
    cancel_reason = models.CharField('سبب الإلغاء', max_length=120, blank=True)
    payment_status = models.CharField('الدفع', max_length=10, choices=Payment.choices, default=Payment.NONE)
    payment_intent = models.CharField('رقم طلب الدفع', max_length=64, blank=True, db_index=True)
    payment_key = models.UUIDField(default=uuid.uuid4, editable=False)
    paid_at = models.DateTimeField('وقت الدفع', null=True, blank=True)
    code = models.CharField('الرمز', max_length=12, unique=True, editable=False)

    class Meta:
        ordering = ('-reserved_at',)
        verbose_name = 'رحلة'
        verbose_name_plural = 'الرحلات'
        constraints = [
            # One open rental per person and per car, enforced by the database.
            models.UniqueConstraint(fields=['user'], condition=models.Q(status__in=['reserved', 'active']),
                                    name='one_open_rental_per_user'),
            models.UniqueConstraint(fields=['car'], condition=models.Q(status__in=['reserved', 'active']),
                                    name='one_open_rental_per_car'),
        ]

    def __str__(self):
        return f'رحلة {self.code}'

    def save(self, *args, **kwargs):
        if not self.code:
            self.code = 'D' + secrets.token_hex(4).upper()
        super().save(*args, **kwargs)

    @property
    def is_open(self):
        return self.status in (self.Status.RESERVED, self.Status.ACTIVE)


class Segment(models.Model):
    """One stretch of driving or waiting inside an active rental."""

    rental = models.ForeignKey(Rental, on_delete=models.CASCADE, related_name='segments')
    mode = models.CharField(max_length=10, choices=Rental.Mode.choices)
    started_at = models.DateTimeField()
    ended_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ('started_at', 'id')


def photo_path(instance, filename):
    return f'inspections/{instance.rental.code}/{instance.phase}-{instance.side}-{secrets.token_hex(4)}.jpg'


class Photo(models.Model):
    """Inspection photos: the four sides before unlocking and after parking."""

    class Phase(models.TextChoices):
        BEFORE = 'before', 'قبل الرحلة'
        AFTER = 'after', 'بعد الرحلة'

    class Side(models.TextChoices):
        FRONT = 'front', 'قدّام'
        BACK = 'back', 'ورا'
        LEFT = 'left', 'اليسار'
        RIGHT = 'right', 'اليمين'

    rental = models.ForeignKey(Rental, on_delete=models.CASCADE, related_name='photos')
    phase = models.CharField('المرحلة', max_length=10, choices=Phase.choices)
    side = models.CharField('الجهة', max_length=10, choices=Side.choices)
    image = models.ImageField(upload_to=photo_path)
    taken_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ('phase', 'side')
        verbose_name = 'صورة فحص'
        verbose_name_plural = 'صور الفحص'
        constraints = [models.UniqueConstraint(fields=['rental', 'phase', 'side'], name='one_photo_per_side')]


class DamageReport(models.Model):
    """What the driver noticed: a scratch, a dent, a dirty seat."""

    rental = models.ForeignKey(Rental, on_delete=models.CASCADE, related_name='damages')
    phase = models.CharField(max_length=10, choices=Photo.Phase.choices)
    note = models.CharField('الملاحظة', max_length=300)
    created_at = models.DateTimeField(auto_now_add=True)
    resolved = models.BooleanField('تمت المعالجة', default=False)

    class Meta:
        ordering = ('-created_at',)
        verbose_name = 'ملاحظة ضرر'
        verbose_name_plural = 'ملاحظات الأضرار'
