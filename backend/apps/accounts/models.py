import hashlib
import secrets
from datetime import timedelta

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager, PermissionsMixin
from django.db import models
from django.utils import timezone

from .phone import normalize_phone


class UserManager(BaseUserManager):
    use_in_migrations = True

    def create_user(self, phone, password=None, **extra):
        user = self.model(phone=normalize_phone(phone), **extra)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_superuser(self, phone, password=None, **extra):
        extra.update(is_staff=True, is_superuser=True)
        return self.create_user(phone, password, **extra)


def license_path(instance, filename):
    return f'licenses/{instance.pk or "new"}-{secrets.token_hex(6)}.jpg'


class User(AbstractBaseUser, PermissionsMixin):
    """One account per person, signed in with a phone number and password.
    Renting needs a driving licence that Teryaq staff approved."""

    class License(models.TextChoices):
        NONE = 'none', 'ما في رخصة'
        PENDING = 'pending', 'قيد المراجعة'
        APPROVED = 'approved', 'مقبولة'
        REJECTED = 'rejected', 'مرفوضة'

    phone = models.CharField('الهاتف', max_length=20, unique=True)
    name = models.CharField('الاسم', max_length=120)
    is_active = models.BooleanField('فعّال', default=True)
    is_staff = models.BooleanField('فريق ترياق', default=False)
    date_joined = models.DateTimeField('تاريخ التسجيل', default=timezone.now)
    license_status = models.CharField('حالة الرخصة', max_length=10, choices=License.choices, default=License.NONE)
    license_number = models.CharField('رقم الرخصة', max_length=40, blank=True)
    license_expiry = models.DateField('انتهاء الرخصة', null=True, blank=True)
    license_photo = models.ImageField('صورة الرخصة', upload_to=license_path, blank=True)
    license_note = models.CharField('ملاحظة المراجعة', max_length=200, blank=True)

    objects = UserManager()

    USERNAME_FIELD = 'phone'
    REQUIRED_FIELDS = ['name']

    class Meta:
        verbose_name = 'مستخدم'
        verbose_name_plural = 'المستخدمون'

    def __str__(self):
        return f'{self.name} ({self.phone})'

    @property
    def can_drive(self):
        return self.license_status == self.License.APPROVED and (
            self.license_expiry is None or self.license_expiry >= timezone.localdate())

    def license_json(self):
        return {'status': self.license_status, 'status_label': self.get_license_status_display(),
                'number': self.license_number, 'expiry': self.license_expiry, 'note': self.license_note,
                'can_drive': self.can_drive}


def hash_secret(secret: str) -> str:
    return hashlib.sha256(secret.encode()).hexdigest()


class ApiToken(models.Model):
    """A bearer token from phone + password. Only a hash of the secret is
    stored, so a database leak does not leak sessions."""

    key_hash = models.CharField(max_length=64, unique=True)
    user = models.ForeignKey(User, on_delete=models.CASCADE, related_name='tokens')
    created_at = models.DateTimeField(auto_now_add=True)
    last_used_at = models.DateTimeField(null=True, blank=True)
    expires_at = models.DateTimeField()

    class Meta:
        verbose_name = 'جلسة دخول'
        verbose_name_plural = 'جلسات الدخول'

    @classmethod
    def issue(cls, user, days=60):
        secret = secrets.token_urlsafe(32)
        token = cls.objects.create(
            key_hash=hash_secret(secret), user=user, expires_at=timezone.now() + timedelta(days=days)
        )
        return token, secret

    @classmethod
    def find(cls, secret: str):
        return (
            cls.objects.select_related('user')
            .filter(key_hash=hash_secret(secret), expires_at__gt=timezone.now())
            .first()
        )
