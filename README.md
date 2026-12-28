# Keni Homestudio iPhone-ra

iOS 16.4 vagy újabb kell hozzá.

## 1. Az igazi app (IPA)

1. Töltsd fel ennek a mappának a **teljes tartalmát** egy új GitHub tárolóba (a `.github` mappát is).
2. Az **Actions** fülön elindul az „iPhone app” feladat. Pár perc múlva a **Releases** oldalon ott lesz a `Keni-Homestudio.ipa`.
3. Windowson a [Sideloadly](https://sideloadly.io) programmal, kábelen telepítsd az iPhone-ra a saját Apple-fiókoddal.
4. Az iPhone-on: Beállítások > Általános > VPN és eszközfelügyelet: bízz meg a saját fiókodban. Ha kéri, kapcsold be a Fejlesztői módot (Beállítások > Adatvédelem és biztonság).

Ingyenes Apple-fiókkal az app 7 napig indul el, utána ugyanígy újra kell telepíteni. Ne töröld előtte, így a dalok megmaradnak.

Macen: `bash build.sh`

## 2. Safariból, telepítés nélkül

1. A tárolóban: Settings > Pages > Branch: `main`, mappa: `/docs`, Save.
2. A kapott címet nyisd meg az iPhone-on Safariban, aztán Megosztás > Főképernyőhöz adás.

Itt a felvétel leáll, ha átlépsz egy másik appba. Az igazi appban tovább megy.
