"""Demo data (not real): tariffs, cars parked around Damascus, demo accounts
and two past trips. Safe to run again: it only adds what is missing."""
import io
import random
from datetime import timedelta

from django.conf import settings
from django.contrib.auth import get_user_model
from django.core.files.base import ContentFile
from django.core.management.base import BaseCommand
from django.db import transaction
from django.utils import timezone
from PIL import Image, ImageDraw

from apps.fleet.models import Car, Photo, Rental, Segment, Tariff

PASSWORD = 'Demo12345'

TARIFFS = [  # name, drive, wait, reserve (ل.س per minute)
    ('اقتصادي', 900, 250, 250),
    ('كهربائي', 1000, 250, 250),
    ('مريح', 1300, 350, 350),
    ('عائلي', 1600, 400, 400),
]

MODELS = [  # make, model, tariff, energy, range km, seats
    ('Kia', 'Picanto', 'اقتصادي', 'petrol', 420, 4),
    ('Hyundai', 'i10', 'اقتصادي', 'petrol', 400, 4),
    ('Kia', 'Rio', 'اقتصادي', 'petrol', 480, 5),
    ('Hyundai', 'Accent', 'اقتصادي', 'petrol', 500, 5),
    ('Renault', 'Zoe', 'كهربائي', 'electric', 300, 5),
    ('BYD', 'Dolphin', 'كهربائي', 'electric', 340, 5),
    ('Toyota', 'Corolla', 'مريح', 'petrol', 560, 5),
    ('Hyundai', 'Elantra', 'مريح', 'petrol', 540, 5),
    ('Kia', 'Sportage', 'عائلي', 'petrol', 520, 5),
    ('Hyundai', 'Tucson', 'عائلي', 'petrol', 500, 5),
]

COLORS = [('أبيض', '#F4F5F7'), ('فضي', '#B8BEC6'), ('أسود', '#23262B'), ('أحمر', '#C8323C'),
          ('أزرق', '#2F5FB3'), ('رمادي', '#6B7178')]

SPOTS = [  # Damascus neighbourhoods (approximate centres)
    ('المزة - الأوتوستراد', 33.5045, 36.2510), ('المالكي', 33.5195, 36.2790), ('أبو رمانة', 33.5170, 36.2850),
    ('الشعلان', 33.5160, 36.2925), ('ساحة الأمويين', 33.5131, 36.2766), ('البرامكة', 33.5060, 36.2905),
    ('كفرسوسة', 33.4985, 36.2720), ('الميدان', 33.4935, 36.3010), ('باب توما', 33.5135, 36.3160),
    ('ركن الدين', 33.5310, 36.2950), ('المهاجرين', 33.5250, 36.2780), ('الحمرا', 33.5135, 36.2990),
    ('مشروع دمر', 33.5300, 36.2280), ('العباسيين', 33.5200, 36.3200), ('القصاع', 33.5180, 36.3120),
    ('الجسر الأبيض', 33.5225, 36.2900), ('الزاهرة', 33.4900, 36.3080), ('المزة - فيلات غربية', 33.5000, 36.2440),
]


def demo_photo(label, color):
    im = Image.new('RGB', (640, 420), '#DDE3E8')
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((90, 170, 550, 300), 40, fill=color, outline='#333', width=4)
    d.rounded_rectangle((170, 110, 450, 190), 30, fill=color, outline='#333', width=4)
    for x in (170, 470):
        d.ellipse((x - 40, 270, x + 40, 350), fill='#222')
    d.text((20, 20), f'DEMO - {label}', fill='#333')
    buf = io.BytesIO()
    im.save(buf, 'JPEG', quality=80)
    return buf.getvalue()


class Command(BaseCommand):
    help = 'Load demo data (not real).'

    @transaction.atomic
    def handle(self, *args, **opts):
        User = get_user_model()
        rnd = random.Random(42)

        def user(phone, name, **extra):
            u = User.objects.filter(phone=phone).first()
            if u is None:
                u = User.objects.create_user(phone, PASSWORD, name=name, **extra)
            return u

        # A public demo shows the password, so the demo admin is staff, never superuser.
        staff = user('+963999000001', 'إدارة ترياق درايف (تجريبي)', is_staff=True,
                     is_superuser=not settings.DRIVE_DEMO)
        if settings.DRIVE_DEMO and staff.is_superuser:
            staff.is_superuser = False
            staff.save(update_fields=['is_superuser'])
        if settings.DRIVE_DEMO:
            from django.contrib.auth.models import Permission
            staff.user_permissions.set(Permission.objects.filter(content_type__app_label__in=['fleet', 'accounts'])
                                       .exclude(codename__startswith='delete_'))
        rami = user('+963999000011', 'رامي تجريبي', license_status='approved', license_number='DM-482913',
                    license_expiry=timezone.localdate() + timedelta(days=900))
        user('+963999000012', 'سلمى تجريبية')

        tariffs = {}
        for i, (name, drive, wait, reserve) in enumerate(TARIFFS):
            tariffs[name], _ = Tariff.objects.get_or_create(
                name=name, defaults={'drive_per_min': drive, 'wait_per_min': wait, 'reserve_per_min': reserve, 'sort': i})

        if not Car.objects.exists():
            n = 0
            for spot, lat, lng in SPOTS:
                for _ in range(rnd.choice((2, 2, 3))):
                    make, model, tariff, energy, rng, seats = rnd.choice(MODELS)
                    color = rnd.choice(COLORS)
                    n += 1
                    Car.objects.create(
                        plate=f'دمشق {rnd.randint(100, 999)}-{rnd.randint(100, 999)}', make=make, model=model,
                        year=rnd.randint(2019, 2025), color_name=color[0], color_hex=color[1], seats=seats,
                        energy=energy, full_range_km=rng, level=rnd.choice((rnd.uniform(35, 100), rnd.uniform(18, 60))),
                        tariff=tariffs[tariff], lat=lat + rnd.uniform(-0.0035, 0.0035),
                        lng=lng + rnd.uniform(-0.0035, 0.0035), address=spot, odometer_km=rnd.randint(8000, 90000))
            # Two cars wait for a refuel so the staff screens have something to show.
            for c in Car.objects.order_by('?')[:2]:
                c.level, c.status = 6, Car.Status.SERVICE
                c.save()

        if not Rental.objects.filter(user=rami).exists():
            cars = list(Car.objects.filter(status=Car.Status.AVAILABLE)[:2])
            for days, drive_min, wait_min, km in ((3, 24, 6, 11.4), (9, 41, 12, 19.8)):
                car = cars.pop()
                t = car.tariff
                start = timezone.now() - timedelta(days=days, hours=2)
                r = Rental.objects.create(
                    user=rami, car=car, status=Rental.Status.FINISHED, drive_per_min=t.drive_per_min,
                    wait_per_min=t.wait_per_min, reserve_per_min=t.reserve_per_min,
                    free_reserve_minutes=settings.DRIVE_FREE_RESERVE_MINUTES,
                    reserved_at=start - timedelta(minutes=7), started_at=start,
                    ended_at=start + timedelta(minutes=drive_min + wait_min), distance_km=km,
                    start_lat=car.lat - 0.01, start_lng=car.lng + 0.012, end_lat=car.lat, end_lng=car.lng,
                    drive_cost=drive_min * t.drive_per_min, wait_cost=wait_min * t.wait_per_min,
                    total=drive_min * t.drive_per_min + wait_min * t.wait_per_min,
                    payment_status=Rental.Payment.PAID, paid_at=start + timedelta(minutes=drive_min + wait_min + 2))
                mid = start + timedelta(minutes=drive_min // 2)
                Segment.objects.create(rental=r, mode='drive', started_at=start, ended_at=mid)
                Segment.objects.create(rental=r, mode='wait', started_at=mid, ended_at=mid + timedelta(minutes=wait_min))
                Segment.objects.create(rental=r, mode='drive', started_at=mid + timedelta(minutes=wait_min),
                                       ended_at=r.ended_at)
                for phase in ('before', 'after'):
                    for side in ('front', 'back', 'left', 'right'):
                        p = Photo(rental=r, phase=phase, side=side)
                        p.image.save(f'{side}.jpg', ContentFile(demo_photo(f'{phase} {side}'.upper(), car.color_hex)),
                                     save=False)
                        p.save()

        self.stdout.write(self.style.SUCCESS(
            f'Demo ready: {Car.objects.count()} cars, {Tariff.objects.count()} tariffs. Password {PASSWORD}.'))
