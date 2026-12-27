"""Teryaq Drive backend settings. Secrets and deployment details come from
environment variables; the defaults are for local development only."""
import os
import sys
from pathlib import Path

import dj_database_url

BASE_DIR = Path(__file__).resolve().parent.parent


def env_bool(name, default=False):
    return os.environ.get(name, str(default)).lower() in ('1', 'true', 'yes')


def env_list(name, default=''):
    return [v for v in os.environ.get(name, default).split(',') if v]


DEBUG = env_bool('DJANGO_DEBUG', False)  # local runs set DJANGO_DEBUG=1
SECRET_KEY = os.environ.get('DJANGO_SECRET_KEY', '')
if not SECRET_KEY:
    if not DEBUG and not (len(sys.argv) > 1 and sys.argv[1] == 'test'):
        raise RuntimeError('DJANGO_SECRET_KEY must be set when DEBUG is off.')
    SECRET_KEY = 'dev-only-insecure-key-do-not-use-in-production'

ALLOWED_HOSTS = env_list('DJANGO_ALLOWED_HOSTS', 'localhost,127.0.0.1')
CSRF_TRUSTED_ORIGINS = env_list('DJANGO_CSRF_TRUSTED_ORIGINS')
# The app's web build calls the API from another origin. Tokens travel in the
# Authorization header, not cookies, so no credentials are allowed.
CORS_ALLOWED_ORIGINS = env_list('DJANGO_CORS_ORIGINS')
CORS_ALLOW_ALL_ORIGINS = DEBUG and not CORS_ALLOWED_ORIGINS
CORS_URLS_REGEX = r'^/(api|media)/.*$'

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',
    'rest_framework',
    'corsheaders',
    'apps.accounts',
    'apps.fleet',
]

MIDDLEWARE = [
    'corsheaders.middleware.CorsMiddleware',
    'django.middleware.security.SecurityMiddleware',
    'whitenoise.middleware.WhiteNoiseMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.locale.LocaleMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

ROOT_URLCONF = 'config.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [BASE_DIR / 'templates'],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

WSGI_APPLICATION = 'config.wsgi.application'

# PostgreSQL in production (DATABASE_URL); SQLite for local runs and tests.
DATABASES = {
    'default': dj_database_url.config(default=f"sqlite:///{BASE_DIR / 'db.sqlite3'}", conn_max_age=60)
}

AUTH_USER_MODEL = 'accounts.User'
LOGIN_URL = '/admin/login/'

AUTH_PASSWORD_VALIDATORS = [
    {'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator', 'OPTIONS': {'min_length': 8}},
    {'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator'},
    {'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator'},
]

LANGUAGE_CODE = 'ar'
LANGUAGES = [('ar', 'العربية'), ('en', 'English')]
TIME_ZONE = 'Asia/Damascus'
USE_I18N = True
USE_TZ = True

STATIC_URL = 'static/'
STATIC_ROOT = BASE_DIR / 'staticfiles'
STORAGES = {
    'default': {'BACKEND': 'django.core.files.storage.FileSystemStorage'},
    'staticfiles': {'BACKEND': 'whitenoise.storage.CompressedManifestStaticFilesStorage'
                    if not DEBUG else 'django.contrib.staticfiles.storage.StaticFilesStorage'},
}
# Licence and car inspection photos. In production MEDIA_ROOT lives on a volume.
MEDIA_URL = '/media/'
MEDIA_ROOT = Path(os.environ.get('DRIVE_MEDIA_ROOT', BASE_DIR / 'media'))
SERVE_MEDIA = DEBUG or env_bool('DRIVE_SERVE_MEDIA', False)
DATA_UPLOAD_MAX_MEMORY_SIZE = 8 * 1024 * 1024
FILE_UPLOAD_MAX_MEMORY_SIZE = 8 * 1024 * 1024
MAX_PHOTO_MB = 6
# The app's web build, served at the site root next to /api and /dash (demo).
if os.environ.get('DRIVE_WEBROOT'):
    WHITENOISE_ROOT = os.environ['DRIVE_WEBROOT']
    WHITENOISE_INDEX_FILE = True

DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'

REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': ['apps.accounts.auth.ApiTokenAuthentication'],
    'DEFAULT_PERMISSION_CLASSES': ['rest_framework.permissions.IsAuthenticated'],
    'DEFAULT_PAGINATION_CLASS': 'rest_framework.pagination.PageNumberPagination',
    'PAGE_SIZE': 20,
    'DEFAULT_THROTTLE_RATES': {'login': '10/min', 'register': '5/min', 'telemetry': '40/min'},
    'UNAUTHENTICATED_USER': None,
}

if not DEBUG:
    SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True

TESTING = len(sys.argv) > 1 and sys.argv[1] == 'test'
if TESTING:
    PASSWORD_HASHERS = ['django.contrib.auth.hashers.MD5PasswordHasher']  # fast tests only
    REST_FRAMEWORK['DEFAULT_THROTTLE_RATES'] = {'login': '1000/min', 'register': '1000/min', 'telemetry': '1000/min'}
    STORAGES['staticfiles'] = {'BACKEND': 'django.contrib.staticfiles.storage.StaticFilesStorage'}

# Trip payments through Teryaq Bank. Teryaq Drive is one merchant there;
# its API key and webhook secret come from the bank's merchant screen.
TERYAQ_BANK_URL = os.environ.get('TERYAQ_BANK_URL', 'http://localhost:8200')
TERYAQ_BANK_API_KEY = os.environ.get('TERYAQ_BANK_API_KEY', '')
TERYAQ_BANK_WEBHOOK_SECRET = os.environ.get('TERYAQ_BANK_WEBHOOK_SECRET', '')
TERYAQ_BANK_TIMEOUT = int(os.environ.get('TERYAQ_BANK_TIMEOUT', '8'))
TERYAQ_PAYMENT_TTL_MINUTES = int(os.environ.get('TERYAQ_PAYMENT_TTL_MINUTES', '60'))
# Where people pay a request: the bank web app link (works on any phone).
TERYAQ_BANK_PAY_LINK = os.environ.get('TERYAQ_BANK_PAY_LINK', 'https://bank.kasemalkhalaf.org/t/pay/{id}')
# Demo or local runs with no bank: every trip counts as paid at once.
TERYAQ_BANK_FAKE = env_bool('TERYAQ_BANK_FAKE', False)

# Renting rules.
DRIVE_FREE_RESERVE_MINUTES = int(os.environ.get('DRIVE_FREE_RESERVE_MINUTES', '15'))
DRIVE_PAID_RESERVE_MINUTES = int(os.environ.get('DRIVE_PAID_RESERVE_MINUTES', '20'))  # then it is cancelled
DRIVE_MIN_LEVEL = int(os.environ.get('DRIVE_MIN_LEVEL', '12'))  # below this a car is hidden until refuelled
# Real cars: unlocking needs the phone within this many metres. 0 = off (demo, desktop browsers).
DRIVE_UNLOCK_RADIUS_M = int(os.environ.get('DRIVE_UNLOCK_RADIUS_M', '0'))
# Public demo: licences are approved at once and login shows the demo accounts.
DRIVE_DEMO = env_bool('DRIVE_DEMO', False)
