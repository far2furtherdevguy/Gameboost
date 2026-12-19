#!/usr/bin/env bash
# Run after `flutter create` in the repo root: copies sources and patches the Android project.
set -e
cp app_src/pubspec.yaml pubspec.yaml
cp app_src/main.dart lib/main.dart
rm -rf test

KT=$(find android/app/src/main/kotlin -name MainActivity.kt | head -n1)
KDIR=$(dirname "$KT")
PKG=$(grep -m1 '^package ' "$KT" | sed 's/package //')
sed "s/PACKAGE_PLACEHOLDER/$PKG/" app_src/MainActivity.kt > "$KT"
sed "s/PACKAGE_PLACEHOLDER/$PKG/" app_src/OverlayService.kt > "$KDIR/OverlayService.kt"

python3 - <<'PY'
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p).read()
perms = '''
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NOTIFICATION_POLICY"/>
    <uses-permission android:name="android.permission.WRITE_SETTINGS"/>
    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.MAIN"/>
            <category android:name="android.intent.category.LAUNCHER"/>
        </intent>
    </queries>
'''
service = '''        <service
            android:name=".OverlayService"
            android:exported="false"
            android:foregroundServiceType="specialUse">
            <property
                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="Shows a floating ping and temperature monitor over games"/>
        </service>
    '''
if 'OverlayService' not in s:
    s = s.replace('<application', perms + '    <application', 1)
    s = s.replace('</application>', service + '</application>', 1)
open(p, 'w').write(s)
PY
echo "Android project patched."
