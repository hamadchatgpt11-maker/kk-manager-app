Kutub Khana Manager - Flutter shell (site andar chalti hai)
1. Naya GitHub repo banayen (private), is zip ke files upload karein.
2. Repo > Settings > Secrets > Actions mein 4 secrets: KEYSTORE_BASE64, KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD (apni keystore khud, chat mein na bhejein).
3. Actions > Build Android > Run workflow. Khatam hone par artifacts mein .aab (Play Store) aur .apk (phone) milenge.
Site ka address lib/main.dart ki pehli const line mein hai.
