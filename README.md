# Griha

A landlord's ledger for one building, for iPhone (iOS 16, installed with TrollStore).

- **Building**: every floor's month at a glance (rent, its own electricity bill, its share of the shared bills),
  what is still to collect, what came in, and what is left after the bills.
- **Bills**: scan with the camera (live edge detection, flattened pages) or pick a photo (edges found
  automatically, corners adjustable); the amount, date, company and meter readings are read off the bill.
  Bills are stored on the phone and can be shared as PDF or images.
- **Notes**: anything worth remembering, tagged to floors.
- **Setup**: tenants, rents (with the month a change starts), fixed monthly shared charges, the meter check.

Shared bills are split equally between the floors that share them; the landlord's own floor takes its share
too. A floor pays its own electricity bill's amount; meter readings only check it.

Data lives in the app's Documents folder (`griha.json` + `Bills/`), visible in Files > On My iPhone > Griha.
Nothing is sent anywhere.

## Build

`bash build.sh` on a Mac with Xcode (no project file). CI (`.github/workflows/build.yml`) runs the logic tests
(`tests/run.sh`), builds `Griha.ipa` and takes simulator screenshots with demo data (`tools/sim_shots.sh`).

Install on the phone over SSH: `bash tools/phone.sh install Griha.ipa`.

Test data in this repo is made up. Never commit real tenant names, rents or bills.
