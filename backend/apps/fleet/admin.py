from django.contrib import admin
from django.utils.html import format_html

from .models import Car, DamageReport, Photo, Rental, Segment, Tariff


@admin.register(Tariff)
class TariffAdmin(admin.ModelAdmin):
    list_display = ('name', 'drive_per_min', 'wait_per_min', 'reserve_per_min', 'sort')
    list_editable = ('sort',)


@admin.register(Car)
class CarAdmin(admin.ModelAdmin):
    list_display = ('plate', 'make', 'model', 'energy', 'level_display', 'status', 'tariff', 'address', 'updated_at')
    list_filter = ('status', 'energy', 'tariff')
    search_fields = ('plate', 'make', 'model', 'address')
    actions = ('refill', 'to_service', 'to_available')

    @admin.display(description='الطاقة', ordering='level')
    def level_display(self, obj):
        return f'{round(obj.level)}%'

    @admin.action(description='تعبئة أو شحن 100%')
    def refill(self, request, queryset):
        n = queryset.update(level=100)
        queryset.filter(status=Car.Status.SERVICE).update(status=Car.Status.AVAILABLE)
        self.message_user(request, f'انعبّت {n} سيارة.')

    @admin.action(description='تحويل للصيانة')
    def to_service(self, request, queryset):
        n = queryset.filter(status=Car.Status.AVAILABLE).update(status=Car.Status.SERVICE)
        self.message_user(request, f'{n} سيارة صارت بالصيانة (المحجوزة والبرحلة ما تغيّرت).')

    @admin.action(description='إرجاع للخدمة')
    def to_available(self, request, queryset):
        n = queryset.filter(status=Car.Status.SERVICE).update(status=Car.Status.AVAILABLE)
        self.message_user(request, f'{n} سيارة رجعت متاحة.')


class PhotoInline(admin.TabularInline):
    model = Photo
    extra = 0
    can_delete = False
    fields = ('phase', 'side', 'preview', 'taken_at')
    readonly_fields = fields

    @admin.display(description='الصورة')
    def preview(self, obj):
        return format_html('<a href="{0}" target="_blank"><img src="{0}" style="height:90px;border-radius:6px"></a>',
                           obj.image.url) if obj.image else '—'

    def has_add_permission(self, request, obj=None):
        return False


class DamageInline(admin.TabularInline):
    model = DamageReport
    extra = 0
    fields = ('phase', 'note', 'resolved', 'created_at')
    readonly_fields = ('phase', 'note', 'created_at')


class SegmentInline(admin.TabularInline):
    model = Segment
    extra = 0
    can_delete = False
    readonly_fields = ('mode', 'started_at', 'ended_at')

    def has_add_permission(self, request, obj=None):
        return False


@admin.register(Rental)
class RentalAdmin(admin.ModelAdmin):
    list_display = ('code', 'user', 'car', 'status', 'reserved_at', 'distance_km', 'total', 'payment_status')
    list_filter = ('status', 'payment_status')
    search_fields = ('code', 'user__phone', 'user__name', 'car__plate')
    date_hierarchy = 'reserved_at'
    inlines = (PhotoInline, DamageInline, SegmentInline)
    readonly_fields = ('code', 'user', 'car', 'status', 'mode', 'drive_per_min', 'wait_per_min', 'reserve_per_min',
                       'free_reserve_minutes', 'reserved_at', 'started_at', 'ended_at', 'distance_km',
                       'reserve_cost', 'drive_cost', 'wait_cost', 'total', 'cancel_reason',
                       'payment_status', 'payment_intent', 'paid_at')
    exclude = ('start_lat', 'start_lng', 'end_lat', 'end_lng', 'last_lat', 'last_lng', 'last_ping_at')

    def has_add_permission(self, request):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(DamageReport)
class DamageAdmin(admin.ModelAdmin):
    list_display = ('rental', 'phase', 'note', 'resolved', 'created_at')
    list_filter = ('resolved', 'phase')
    list_editable = ('resolved',)
