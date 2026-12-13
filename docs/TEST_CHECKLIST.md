# ZDM test checklist (Roman Urdu)

Har line ke aage ✓ ya ✗ lagayein. Jo ✗ ho, us ka screenshot ya ek line likh kar bhej dein ke kya hua.

## Files kahan se lein
- GitHub par build ka page kholein (sajji007 account se sign in ho kar): Actions → build run 49070163111.
- Page ke neeche **Artifacts** mein teen zip hain:
  - `zdm-windows-UNVERIFIED`: is mein `ZDM-Setup-1.0.0.exe` (PC ke liye)
  - `zdm-android-UNVERIFIED`: is mein `app-release.apk` (phone ke liye). AAB sirf Play Store ke liye hai, use phone par nahi lagana.
  - `zahitech-license-generator-INTERNAL`: License Generator (sirf aap ke apne PC ke liye, kisi gahak ko nahi dena)

## Hissa 1: Windows PC (pehle yeh)
1. `ZDM-Setup-1.0.0.exe` chalayein. Install ho kar desktop par icon aaye. Windows "unknown publisher" ka warning de to "More info → Run anyway".
2. Pehli dafa wizard khule: karobar ka naam, malik, phone, admin username/password, godown ka naam bharein.
3. Jo **backup recovery code** dikhe, kaghaz par likh lein. Yeh dobara nahi dikhega.
4. Admin se login karein. Dashboard khule aur upar "trial" likha ho (14 din).
5. 2 product banayein (aik ke do unit, maslan Carton aur Piece), qeemat ke saath.
6. Purchase se 100 maal godown mein layein. Stock screen par 100 nazar aaye.
7. Aik gahak banayein aur us ko udhaar par sale karein. Invoice ka total sahi ho.
8. Invoice print ya PDF karein. Upar logo aur karobar ka naam aaye, Urdu theek dikhe.
9. Us gahak se wasooli (receipt) lein. Gahak ka balance kam ho.
10. Stock count karein: ginti 97 likh kar post karein. Stock 97 ho jaye.
11. Gahak ka khaas rate lagayein (Customers → gahak kholein → **Special rates**). Nayi sale mein wohi rate aaye.
12. USB barcode scanner ho to sale mein barcode scan karein. Product khud aa jaye.
13. Keyboard: F2 se nayi sale, F3 gahak, F4 products khulein.
14. Reports kholein: sale aur gahak ke balance ki report sahi figures dikhaye.
15. Backup banayein, phir Restore karein (recovery code ya backup password maangega). Data wapas wohi ho.
16. Program band kar ke dobara kholein. Sab data mehfooz ho.

## Hissa 2: Android phone
1. `app-release.apk` phone par install karein ("is source se install" ki ijazat aik dafa dein).
2. PC aur phone aik hi Wi-Fi par hon. PC par Windows Firewall poochay to "Private networks" par Allow karein.
3. PC par Sync → Pair device kholein, phone par "Connect to office" se QR scan karein.
4. Phone par salesman se login kar ke aik sale karein. Signature karwayein aur photo lein.
5. "Add location" dabayein. Phone location ki ijazat maange, dein.
6. Sync karein. PC par wohi sale, signature, photo aur location nazar aaye.
7. Phone ke camera se barcode scan kar ke product chunein.
8. Wi-Fi band kar ke phone par aik aur sale karein (offline). Wi-Fi wapas aane par sync ho jaye.

## Hissa 3: License key banana (sirf aik dafa)
1. License Generator wali zip apne PC par kholein aur program chalayein.
2. "Create the Zahi Tech signing key" par mazboot password do dafa likh kar **Create key** dabayein.
3. Jo file ka pata dikhaye, us file ko USB mein copy kar ke password ke saath sambhal kar rakhein. Yeh file aur password kabhi kisi ko na bhejein, na GitHub par daalein.
4. Ab "Public key" tab kholein aur **Copy** dabayein.
5. Woh public key yahan chat mein bhej dein. Yeh public hai, bhejna mehfooz hai.
6. Main aap se pooch kar use GitHub mein daal kar nayi build chalaunga. Us build mein trial ke baad license se activation chalegi.
