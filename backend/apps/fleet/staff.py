"""Staff live map of the fleet (inside the admin site)."""
from django.contrib.admin.views.decorators import staff_member_required
from django.http import JsonResponse
from django.shortcuts import render

from .models import Car, Rental


@staff_member_required
def fleet_map(request):
    return render(request, 'fleet/map.html', {'title': 'خريطة السيارات'})


@staff_member_required
def fleet_map_data(request):
    open_by_car = {r.car_id: r for r in Rental.objects.select_related('user').filter(status__in=['reserved', 'active'])}
    cars = []
    for c in Car.objects.all():
        r = open_by_car.get(c.id)
        cars.append({'id': c.id, 'name': f'{c.make} {c.model}', 'plate': c.plate, 'lat': c.lat, 'lng': c.lng,
                     'status': c.status, 'status_label': c.get_status_display(), 'level': round(c.level),
                     'energy': c.energy, 'who': r.user.name if r else None, 'mode': r.mode if r else None})
    counts = {s: sum(1 for c in cars if c['status'] == s) for s, _ in Car.Status.choices}
    return JsonResponse({'cars': cars, 'counts': counts})
