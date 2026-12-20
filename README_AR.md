# MyVSExtras — مشروع دايلب مخصص لـ Video Star

هذا المشروع هو القاعدة الأساسية للدايلب الخاص فيك. يحتوي حالياً على **زر عائم `+`** قابل للسحب على الشاشة يفتح قائمة تجريبية للتأكد أن الدايلب يعمل بنجاح داخل **Video Star** بدون التأثير على `VSQRLocal.dylib`.

كل ميزة جديدة تطلبها مستقبلاً سنضيفها مباشرة داخل ملف `Tweak.xm` ثم تعيد البناء.

## خطوات بناء ملف `MyVSExtras.dylib` مجاناً (من الآيفون أو الكمبيوتر)

1. أنشئ مستودعاً (Repository) جديداً على **GitHub** (يمكنك جعله Private أو Public).
2. ارفع جميع الملفات الموجودة في هذا المجلد (تأكد من وجود المجلد المخفي `.github/workflows/build.yml`).
3. اذهب إلى تبويب **Actions** في المستودع.
4. اضغط على **Build MyVSExtras.dylib** ثم **Run workflow** (أو سيعمل تلقائياً عند كل `push`).
5. بعد انتهاء البناء (حوالي دقيقتين)، افتح النتيجة واضغط على **MyVSExtras-dylib** لتحميل ملف **`MyVSExtras.dylib`**.
6. احقن `MyVSExtras.dylib` داخل ملف الـ IPA بجانب `VSQRLocal.dylib` باستخدام أداة التوقيع/الحقن التي تستخدمها.

## الملفات
- `Tweak.xm`: كود المميزات (هنا تُضاف كل ميزة جديدة).
- `Makefile`: إعدادات البناء لبنية `arm64`.
- `control`: بيانات الحزمة.
- `MyVSExtras.plist`: فلتر يستهدف `com.frontierdesign.videostar`.
- `.github/workflows/build.yml`: ملف البناء التلقائي عبر GitHub Actions.
