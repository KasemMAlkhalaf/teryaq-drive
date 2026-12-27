from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from django.utils.html import format_html
from django.contrib.auth.forms import UserChangeForm, UserCreationForm

from .models import User


class DriveUserCreationForm(UserCreationForm):
    class Meta:
        model = User
        fields = ('phone', 'name')


class DriveUserChangeForm(UserChangeForm):
    class Meta:
        model = User
        fields = '__all__'


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    form = DriveUserChangeForm
    add_form = DriveUserCreationForm
    ordering = ('-date_joined',)
    list_display = ('name', 'phone', 'license_status', 'is_active', 'is_staff', 'date_joined')
    list_filter = ('license_status', 'is_active', 'is_staff')
    actions = ('approve_license', 'reject_license')
    search_fields = ('name', 'phone')
    fieldsets = (
        (None, {'fields': ('phone', 'name', 'password')}),
        ('رخصة القيادة', {'fields': ('license_status', 'license_number', 'license_expiry', 'license_photo',
                                    'license_preview', 'license_note')}),
        ('الصلاحيات', {'fields': ('is_active', 'is_staff', 'is_superuser', 'groups', 'user_permissions')}),
        ('التواريخ', {'fields': ('last_login', 'date_joined')}),
    )
    readonly_fields = ('license_preview',)

    @admin.display(description='الصورة')
    def license_preview(self, obj):
        if not obj.license_photo:
            return '—'
        return format_html('<a href="{0}" target="_blank"><img src="{0}" style="max-height:220px;border-radius:8px"></a>',
                           obj.license_photo.url)

    @admin.action(description='قبول الرخصة')
    def approve_license(self, request, queryset):
        n = queryset.exclude(license_photo='').update(license_status=User.License.APPROVED, license_note='')
        self.message_user(request, f'انقبلت {n} رخصة.')

    @admin.action(description='رفض الرخصة')
    def reject_license(self, request, queryset):
        n = queryset.update(license_status=User.License.REJECTED, license_note='الصورة مو واضحة، ارفعها من جديد.')
        self.message_user(request, f'انرفضت {n} رخصة.')

    add_fieldsets = ((None, {'classes': ('wide',), 'fields': ('phone', 'name', 'password1', 'password2')}),)
