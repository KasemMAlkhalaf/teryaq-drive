# Teryaq Drive · ترياق درايف

**Car sharing by the minute, in an Arabic app for Damascus.**

🔗 **Live demo:** [drive.kasemalkhalaf.org](https://drive.kasemalkhalaf.org)
The demo accounts are shown on the sign-in page.

![Teryaq Drive: pick a car, reserve it, drive, pay](docs/app.jpg)

| Sign in | Cars on the map | Unpaid trip | Receipt |
|---|---|---|---|
| ![](docs/welcome.jpg) | ![](docs/map.jpg) | ![](docs/unpaid.jpg) | ![](docs/receipt.jpg) |

- **Cars on the map:** every free car around you appears on the map with its fuel or battery level, how far it can still drive, how far it is from you on foot, and its price. Filters show economy, comfort, family or electric cars.
- **Reserve for free:** reserving a car holds it for 15 minutes for free while you walk to it. After that the waiting time costs a little per minute, and the reservation ends on its own if you never come.
- **Photos before and after:** before the car opens you take a photo of each side, front, back, left and right, and you can report any damage you see. You take the same photos again when you park, so nobody is blamed for a scratch they didn't make.
- **Pay by the minute:** driving and waiting are priced per minute, and waiting costs less, for when you stop for a coffee and keep the car. The amount, the time and the distance update live while you drive, and the car's position follows the phone's GPS.
- **Pay with Teryaq Bank:** at the end of the trip the app shows the bill and opens Teryaq Bank to pay it with your wallet PIN. The bank confirms the payment back to Drive, and a trip that isn't paid stops you from booking the next car.
- **Driving licence:** a new user sends a photo of their licence, and the team approves it before the first trip.
- **For the team:** a dashboard for cars, prices, trips, photos and damage reports, licence approval, and a live map of the whole fleet.

Built with Python, Django REST Framework and Flutter, and runs in Docker.

Pays through [Teryaq Bank](https://github.com/KasemMAlkhalaf/teryaq-bank).
