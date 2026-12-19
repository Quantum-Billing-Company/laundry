# Quantum Laundry: free offline laundry and dry cleaning POS

A point of sale and management app for laundries and dry cleaners on Android and Windows. It runs fully offline: orders, customers and the price list stay in a database on the phone, tablet or PC, and one Windows PC can serve the shop's other devices on the local network.

**Website:** [docs/](docs/index.html), for https://quantum-billing-company.github.io/laundry/ · [Privacy policy](docs/privacy.html)

**Languages:** English and العربية (right-to-left), for the screens and for every printout.

## Features

- **Orders**
  - A ticket number and a barcode for every order, with the customer, pieces, notes per garment, rack, staff member and the promised ready time.
  - Status from received to washing, ready, out for delivery and delivered. Late and express orders come first, and ready orders show how long they have waited.
  - Express orders get a surcharge (a percent of the garments) and a shorter ready time. Ready times follow the shop's usual hours.
  - Scan the ticket at the counter to find an order, take what is still due and hand it over in one step.
- **Price list:** each garment has a price for wash and iron, dry cleaning, ironing only and washing only, plus household items, washing by the kilo, extras and supplies with stock. A sample price list is added on the first start, in Arabic or English.
- **Printing**
  - 80 mm or 58 mm thermal receipts with the logo, the ticket's barcode, the ready time and what is due, in one to three copies.
  - A tag for every piece, on a roll or on labels, printed with the receipt if you choose.
  - A4 tax invoices and customer statements.
  - Direct printing to a network receipt printer (ESC/POS on port 9100), with a test print and the cash drawer.
- **Pickup and delivery:** pickups and deliveries by driver and time, the address on the map, an order taken straight from a pickup, a delivery charge, and confirmations and reminders by WhatsApp or email.
- **Customers**
  - Found by phone, with a duplicate check. Preferences, address, discount, and business details (CR and VAT number, checked) for hotels and companies.
  - Prepaid credit with a bonus on top-ups, orders paid from it, payments on account and a statement.
  - WhatsApp messages when an order is received or ready, in the shop's own words.
- **Shop server for several devices**
  - Turn on the shop server on the Windows PC in Settings › Shop server. It shows its addresses, a pairing code and a QR code.
  - Tills, tablets and drivers' phones on the same network connect by scanning the code, finding the server on the network or typing its address. They then read and write the PC's database, so every device sees the same orders.
  - ZATCA signing and reporting run on the server for every device.
- **Staff:** managers, cashiers, washers, pressers and drivers with working hours, salary and commission. With one person, nothing asks for staff.
- **Saudi Arabia (ZATCA)**
  - Tax invoices with the QR code.
  - Phase 2 (Fatoora): connect the device with an OTP, each invoice is signed and reported, and voiding a signed invoice issues a credit note, as in Quantum POS.
- **Reports** with PDF export: orders, services, garments, deliveries, staff, customers, sales, product profit, tax, expenses, purchases, receivables, payables and supplies stock.
- **Supplies, purchases and expenses** with laundry expense categories, and suppliers.
- **Backup and restore** of the whole database to a single file.

## Windows

- **Install:** `quantum-laundry-setup.exe` installs for the current user, with no admin prompt.
- **Data:** the database is in `%APPDATA%\QuantumLaundry`, never in the program folder. Upgrades keep it, and uninstalling asks before it deletes it.
- **Updates:** the app checks the latest GitHub release and offers the new version.
- **Shop server:** listens on port 8787 (changeable) and answers discovery on UDP 8788. Windows may ask to allow it through the firewall the first time.
- `QUANTUM_LAUNDRY_DB` set to a file path makes the app use that database file instead.

## License

[PolyForm Shield 1.0.0](LICENSE), Copyright (c) 2026 Quantum Billing, LLC.

Bundled fonts are under the SIL Open Font License: [Cairo](assets/fonts/Cairo-OFL.txt) for body text and [Lalezar](assets/fonts/Lalezar-OFL.txt) for Arabic headings.

You can use the app for free, including to run a shop or business. You may not sell it, or use its code to provide a product that competes with it.

Need branches, accounting or more users? See [Quantum Billing](https://www.quantum-billing.com/en), from the same team.

## Building

No local Flutter install is needed. The GitHub Actions workflows handle it:

- [`.github/workflows/android.yml`](.github/workflows/android.yml) runs `flutter create`, builds the APK and AAB and uploads them as artifacts. A `v*` tag publishes to Google Play when the Play key is set.
- [`.github/workflows/windows.yml`](.github/workflows/windows.yml) builds the Windows app, the zip and the Inno Setup installer ([`installer/quantum-laundry.iss`](installer/quantum-laundry.iss)), then checks that an upgrade and an uninstall keep the data.
- [`.github/workflows/zatca.yml`](.github/workflows/zatca.yml) runs the tests, including a live onboarding and reporting with ZATCA's developer portal.
- [`.github/workflows/screenshots.yml`](.github/workflows/screenshots.yml) takes the store and website screenshots on an Android emulator, in English and Arabic.

To build locally instead (use `--platforms windows` for Windows):

```sh
flutter create --org com.quantumbilling --project-name laundry_manager --platforms android .
flutter pub get
flutter run
```
