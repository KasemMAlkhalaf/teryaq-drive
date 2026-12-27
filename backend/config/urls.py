from django.conf import settings
from django.contrib import admin
from django.http import JsonResponse
from django.urls import include, path, re_path
from django.views.static import serve

from apps.accounts import views as accounts
from apps.fleet import staff
from apps.fleet import views as fleet

admin.site.site_header = 'إدارة ترياق درايف'
admin.site.site_title = 'ترياق درايف'
admin.site.index_title = 'لوحة التحكم'
admin.site.index_template = 'fleet/admin_index.html'


def health(request):
    return JsonResponse({'ok': True, 'service': 'teryaq-drive'})


def config(request):
    """What the app needs before signing in."""
    return JsonResponse({'demo': settings.DRIVE_DEMO, 'bank_fake': settings.TERYAQ_BANK_FAKE,
                         'free_reserve_minutes': settings.DRIVE_FREE_RESERVE_MINUTES,
                         'paid_reserve_minutes': settings.DRIVE_PAID_RESERVE_MINUTES,
                         'unlock_radius_m': settings.DRIVE_UNLOCK_RADIUS_M})


api = [
    path('health', health),
    path('config', config),
    path('auth/register', accounts.RegisterView.as_view()),
    path('auth/login', accounts.LoginView.as_view()),
    path('auth/logout', accounts.LogoutView.as_view()),
    path('auth/me', accounts.MeView.as_view()),
    path('auth/password', accounts.ChangePasswordView.as_view()),
    path('license', fleet.LicenseView.as_view()),
    path('cars', fleet.CarsView.as_view()),
    path('cars/<int:pk>', fleet.CarView.as_view()),
    path('rentals', fleet.RentalsView.as_view()),
    path('rentals/current', fleet.CurrentView.as_view()),
    path('rentals/<int:pk>', fleet.RentalView.as_view()),
    path('rentals/<int:pk>/photos', fleet.PhotoView.as_view()),
    path('rentals/<int:pk>/telemetry', fleet.TelemetryView.as_view()),
    path('rentals/<int:pk>/<str:what>', fleet.RentalActionView.as_view()),
    path('bank/webhook', fleet.BankWebhookView.as_view()),
]

urlpatterns = [
    path('admin/fleet-map/', staff.fleet_map, name='fleet-map'),
    path('admin/fleet-map.json', staff.fleet_map_data, name='fleet-map-data'),
    path('admin/', admin.site.urls),
    path('api/', include(api)),
]

if settings.SERVE_MEDIA:
    urlpatterns += [re_path(r'^media/(?P<path>.*)$', serve, {'document_root': settings.MEDIA_ROOT})]
