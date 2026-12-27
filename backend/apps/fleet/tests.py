import io
import json
import shutil
import tempfile
from datetime import timedelta
from unittest import mock

from django.contrib.auth import get_user_model
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings
from django.utils import timezone
from PIL import Image
from rest_framework.test import APIClient

from apps.accounts.models import ApiToken

from . import bank, rentals
from .models import Car, Rental, Tariff

User = get_user_model()
MEDIA = tempfile.mkdtemp()
SIDES = ('front', 'back', 'left', 'right')


def jpeg(color='red'):
    buf = io.BytesIO()
    Image.new('RGB', (40, 30), color).save(buf, 'JPEG')
    return SimpleUploadedFile('p.jpg', buf.getvalue(), content_type='image/jpeg')


@override_settings(MEDIA_ROOT=MEDIA, TERYAQ_BANK_FAKE=True, DRIVE_DEMO=False, DRIVE_UNLOCK_RADIUS_M=0)
class Base(TestCase):
    @classmethod
    def tearDownClass(cls):
        super().tearDownClass()
        shutil.rmtree(MEDIA, ignore_errors=True)

    def setUp(self):
        self.tariff = Tariff.objects.create(name='اقتصادي', drive_per_min=900, wait_per_min=250, reserve_per_min=250)
        self.car = Car.objects.create(plate='دمشق 1', make='Kia', model='Rio', year=2022, color_name='أبيض',
                                      tariff=self.tariff, lat=33.51, lng=36.28, level=80, full_range_km=500)
        self.user = self.make_user('+963999000011', approved=True)
        self.api = self.client_for(self.user)

    def make_user(self, phone, approved=False):
        return User.objects.create_user(phone, 'Demo12345', name='تجريبي',
                                        license_status='approved' if approved else 'none')

    def client_for(self, user):
        c = APIClient()
        _, secret = ApiToken.issue(user)
        c.credentials(HTTP_AUTHORIZATION=f'Bearer {secret}')
        return c

    def reserve(self, api=None, car=None):
        return (api or self.api).post('/api/rentals', {'car': (car or self.car).id}, format='json')

    def photos(self, rid, phase, api=None):
        for side in SIDES:
            r = (api or self.api).post(f'/api/rentals/{rid}/photos', {'phase': phase, 'side': side, 'image': jpeg()},
                                       format='multipart')
            self.assertEqual(r.status_code, 201, r.content)

    def shift(self, rid, minutes):
        """Move a rental's clock back, as if `minutes` had passed."""
        r = Rental.objects.get(pk=rid)
        d = timedelta(minutes=minutes)
        Rental.objects.filter(pk=rid).update(
            reserved_at=r.reserved_at - d, started_at=r.started_at - d if r.started_at else None)
        for s in r.segments.all():
            s.started_at -= d
            if s.ended_at:
                s.ended_at -= d
            s.save()


class CarsTests(Base):
    def test_list_is_public_and_sorted_by_distance(self):
        far = Car.objects.create(plate='دمشق 2', make='Kia', model='Rio', year=2022, color_name='أسود',
                                 tariff=self.tariff, lat=33.60, lng=36.40)
        Car.objects.create(plate='دمشق 3', make='Kia', model='Rio', year=2022, color_name='أسود',
                           tariff=self.tariff, lat=33.51, lng=36.28, level=5)  # too empty to rent
        r = APIClient().get('/api/cars?lat=33.511&lng=36.281')
        self.assertEqual(r.status_code, 200)
        ids = [c['id'] for c in r.json()['cars']]
        self.assertEqual(ids, [self.car.id, far.id])
        c = r.json()['cars'][0]
        self.assertEqual(c['range_km'], 400)
        self.assertLess(c['distance_m'], 200)
        self.assertEqual(c['tariff']['free_reserve_minutes'], 15)


class LicenseTests(Base):
    def test_no_licence_no_rental(self):
        api = self.client_for(self.make_user('+963999000012'))
        r = self.reserve(api)
        self.assertEqual(r.status_code, 403)

    def test_upload_goes_to_review_and_admin_approves(self):
        u = self.make_user('+963999000012')
        api = self.client_for(u)
        r = api.post('/api/license', {'number': 'DM-1', 'photo': jpeg()}, format='multipart')
        self.assertEqual(r.status_code, 201, r.content)
        self.assertEqual(r.json()['status'], 'pending')
        self.assertEqual(self.reserve(api).status_code, 403)
        User.objects.filter(pk=u.pk).update(license_status='approved')
        self.assertEqual(self.reserve(api).status_code, 201)

    def test_rejects_non_images_and_expired(self):
        api = self.client_for(self.make_user('+963999000012'))
        bad = SimpleUploadedFile('x.jpg', b'not an image', content_type='image/jpeg')
        self.assertEqual(api.post('/api/license', {'number': 'DM-1', 'photo': bad}, format='multipart').status_code, 400)
        r = api.post('/api/license', {'number': 'DM-1', 'expiry': '2001-01-01', 'photo': jpeg()}, format='multipart')
        self.assertEqual(r.status_code, 400)

    @override_settings(DRIVE_DEMO=True)
    def test_demo_approves_at_once(self):
        api = self.client_for(self.make_user('+963999000012'))
        r = api.post('/api/license', {'number': 'DM-1', 'photo': jpeg()}, format='multipart')
        self.assertTrue(r.json()['can_drive'])


class TripTests(Base):
    def test_full_trip(self):
        r = self.reserve()
        self.assertEqual(r.status_code, 201, r.content)
        rid = r.json()['id']
        self.car.refresh_from_db()
        self.assertEqual(self.car.status, 'reserved')
        self.assertNotIn(self.car.id, [c['id'] for c in APIClient().get('/api/cars').json()['cars']])

        # Can't start before the four photos.
        self.assertEqual(self.api.post(f'/api/rentals/{rid}/start').status_code, 409)
        self.photos(rid, 'before')
        self.api.post(f'/api/rentals/{rid}/damage', {'phase': 'before', 'note': 'خدش عالباب اليمين'}, format='json')
        self.shift(rid, 5)  # 5 minutes walking: still free
        r = self.api.post(f'/api/rentals/{rid}/start')
        self.assertEqual(r.status_code, 200, r.content)
        self.assertEqual(r.json()['status'], 'active')
        self.assertEqual(r.json()['bill']['reserve_cost'], 0)
        self.car.refresh_from_db()
        self.assertTrue(self.car.engine_on and not self.car.locked)

        # Drive 1 km north, then wait.
        self.api.post(f'/api/rentals/{rid}/telemetry', {'lat': 33.51, 'lng': 36.28}, format='json')
        Rental.objects.filter(pk=rid).update(last_ping_at=timezone.now() - timedelta(seconds=60))
        t = self.api.post(f'/api/rentals/{rid}/telemetry', {'lat': 33.519, 'lng': 36.28}, format='json').json()
        self.assertAlmostEqual(t['distance_km'], 1.0, delta=0.05)
        self.assertLess(Car.objects.get(pk=self.car.pk).level, 80)
        self.shift(rid, 10)
        self.assertEqual(self.api.post(f'/api/rentals/{rid}/mode', {'mode': 'wait'}, format='json').status_code, 200)
        self.car.refresh_from_db()
        self.assertTrue(self.car.locked and not self.car.engine_on)
        self.shift(rid, 4)

        # Can't finish before the after photos.
        self.assertEqual(self.api.post(f'/api/rentals/{rid}/finish').status_code, 409)
        self.photos(rid, 'after')
        r = self.api.post(f'/api/rentals/{rid}/finish')
        self.assertEqual(r.status_code, 200, r.content)
        b = r.json()['bill']
        self.assertEqual(b['drive_minutes'], 10)
        self.assertEqual(b['wait_minutes'], 4)
        self.assertEqual(b['total'], 10 * 900 + 4 * 250)
        rental = Rental.objects.get(pk=rid)
        self.assertEqual(rental.payment_status, 'paid')  # fake bank
        self.car.refresh_from_db()
        self.assertEqual(self.car.status, 'available')
        self.assertAlmostEqual(self.car.lat, 33.519, places=3)
        self.assertEqual(len(r.json()['photos']['after']), 4)
        self.assertEqual(len(r.json()['damages']), 1)

    def test_paid_reservation_after_free_minutes(self):
        rid = self.reserve().json()['id']
        self.photos(rid, 'before')
        self.shift(rid, 18)  # 3 minutes over the free 15
        r = self.api.post(f'/api/rentals/{rid}/start').json()
        self.assertEqual(r['bill']['reserve_cost'], 3 * 250)

    def test_reservation_expires_and_is_charged(self):
        rid = self.reserve().json()['id']
        self.shift(rid, 15 + 20 + 1)
        r = self.api.get('/api/rentals/current').json()
        self.assertIsNone(r['rental'])
        rental = Rental.objects.get(pk=rid)
        self.assertEqual(rental.status, 'cancelled')
        self.assertEqual(rental.total, 20 * 250)
        self.car.refresh_from_db()
        self.assertEqual(self.car.status, 'available')

    def test_cancel_within_free_time_costs_nothing(self):
        rid = self.reserve().json()['id']
        r = self.api.post(f'/api/rentals/{rid}/cancel')
        self.assertEqual(r.json()['status'], 'cancelled')
        self.assertEqual(r.json()['bill']['total'], 0)
        self.assertEqual(r.json()['payment']['status'], 'none')

    def test_one_car_one_person(self):
        other = self.client_for(self.make_user('+963999000013', approved=True))
        self.assertEqual(self.reserve().status_code, 201)
        self.assertEqual(self.reserve(other).status_code, 409)
        car2 = Car.objects.create(plate='دمشق 9', make='Kia', model='Rio', year=2022, color_name='أسود',
                                  tariff=self.tariff, lat=33.5, lng=36.2)
        self.assertEqual(self.reserve(car=car2).status_code, 409)  # already has one

    def test_others_cannot_touch_my_rental(self):
        rid = self.reserve().json()['id']
        other = self.client_for(self.make_user('+963999000013', approved=True))
        self.assertEqual(other.get(f'/api/rentals/{rid}').status_code, 404)
        self.assertEqual(other.post(f'/api/rentals/{rid}/cancel').status_code, 404)

    def test_gps_jump_is_not_counted(self):
        rid = self.reserve().json()['id']
        self.photos(rid, 'before')
        self.api.post(f'/api/rentals/{rid}/start')
        r = self.api.post(f'/api/rentals/{rid}/telemetry', {'lat': 33.9, 'lng': 36.9}, format='json').json()
        self.assertEqual(r['distance_km'], 0)

    @override_settings(DRIVE_UNLOCK_RADIUS_M=150)
    def test_unlock_needs_to_be_near(self):
        rid = self.reserve().json()['id']
        self.photos(rid, 'before')
        self.assertEqual(self.api.post(f'/api/rentals/{rid}/start', {'lat': 33.53, 'lng': 36.28}, format='json').status_code, 409)
        self.assertEqual(self.api.post(f'/api/rentals/{rid}/start', {'lat': 33.5101, 'lng': 36.2801}, format='json').status_code, 200)


@override_settings(TERYAQ_BANK_FAKE=False, TERYAQ_BANK_API_KEY='k1.secret', TERYAQ_BANK_WEBHOOK_SECRET='whsec')
class BankTests(Base):
    def run_trip(self):
        rid = self.reserve().json()['id']
        self.photos(rid, 'before')
        self.api.post(f'/api/rentals/{rid}/start')
        self.shift(rid, 3)
        self.photos(rid, 'after')
        return rid

    def test_trip_waits_for_bank_payment_and_blocks_next_rental(self):
        calls = []

        def fake(method, url, headers, body):
            calls.append((method, url, headers.get('Idempotency-Key'), body))
            return 201, {'data': {'id': 'pi_123', 'status': 'requires_payment'}}

        rid = self.run_trip()
        with mock.patch.object(bank, 'transport', fake), self.captureOnCommitCallbacks(execute=True):
            r = self.api.post(f'/api/rentals/{rid}/finish').json()
        r = self.api.get(f'/api/rentals/{rid}').json()
        self.assertEqual(r['payment']['status'], 'pending')
        self.assertEqual(r['payment']['link'], 'https://bank.kasemalkhalaf.org/t/pay/pi_123')
        self.assertEqual(calls[0][3]['amount_minor'], 3 * 900 * 100)
        self.assertEqual(self.reserve().status_code, 402)  # unpaid trip

        body = json.dumps({'type': 'payment.succeeded', 'data': {'id': 'pi_123', 'status': 'succeeded'}}).encode()
        bad = APIClient().post('/api/bank/webhook', body, content_type='application/json', HTTP_TERYAQ_SIGNATURE='t=1,v1=x')
        self.assertEqual(bad.status_code, 400)
        ok = APIClient().post('/api/bank/webhook', body, content_type='application/json',
                              HTTP_TERYAQ_SIGNATURE=bank.sign(body, 'whsec'))
        self.assertEqual(ok.status_code, 200)
        self.assertEqual(Rental.objects.get(pk=rid).payment_status, 'paid')
        self.assertEqual(self.reserve().status_code, 201)

    def test_bank_down_then_retry(self):
        rid = self.run_trip()

        def down(*a):
            raise OSError('down')

        with mock.patch.object(bank, 'transport', down), self.captureOnCommitCallbacks(execute=True):
            self.api.post(f'/api/rentals/{rid}/finish')
        self.assertEqual(Rental.objects.get(pk=rid).payment_status, 'pending')
        self.assertEqual(Rental.objects.get(pk=rid).payment_intent, '')
        ok = lambda m, u, h, b: (201, {'data': {'id': 'pi_9', 'status': 'requires_payment'}})
        with mock.patch.object(bank, 'transport', ok):
            r = self.api.post(f'/api/rentals/{rid}/pay').json()
        self.assertEqual(r['payment']['intent'], 'pi_9')

    def test_expired_request_gets_a_new_one(self):
        rid = self.run_trip()
        first = lambda m, u, h, b: (201, {'data': {'id': 'pi_old', 'status': 'requires_payment'}})
        with mock.patch.object(bank, 'transport', first), self.captureOnCommitCallbacks(execute=True):
            self.api.post(f'/api/rentals/{rid}/finish')
        keys = []

        def later(method, url, headers, body):
            if method == 'GET':
                return 200, {'data': {'id': 'pi_old', 'status': 'expired'}}
            keys.append(headers['Idempotency-Key'])
            return 201, {'data': {'id': 'pi_new', 'status': 'requires_payment'}}

        old_key = str(Rental.objects.get(pk=rid).payment_key)
        with mock.patch.object(bank, 'transport', later):
            r = self.api.post(f'/api/rentals/{rid}/pay').json()
        self.assertEqual(r['payment']['intent'], 'pi_new')
        self.assertNotEqual(keys[0], old_key)
