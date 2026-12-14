# بناء Harbor باستخدام Codemagic

يوفر Codemagic خدمة بناء مستقلة يمكن تشغيلها يدويًا عند تعذّر تخصيص خادم في GitHub Actions. يعرّف ملف `codemagic.yaml` في جذر المستودع مساري البناء. تظل خيارات `Build Runner` في GitHub Actions متاحة كالمعتاد.

## إعداد الحساب وربط المستودع

1. افتح [Codemagic](https://codemagic.io/) وسجّل الدخول إلى حساب شخصي فردي. راجع رصيد البناء واترك الفوترة الإضافية غير مفعّلة لتبقى ضمن الدقائق المجانية. تستخدم المسارات `Mac mini M2`، وتشمل الخطة الفردية 500 دقيقة شهريًا على أجهزة M2 وفق وثائق الخدمة. [أسعار وخطط Codemagic](https://docs.codemagic.io/billing/pricing/)
2. من **Applications** اختر **Add application** ثم **GitHub**. عند طلب الربط اختر **Authorize integration**، وثبّت تطبيق GitHub باسم **Codemagic CI/CD** على حساب `Kkhalid07`. يمكنك قصر صلاحية الوصول على مستودع `Kkhalid07/harbor-ios`. [ربط مستودعات GitHub](https://docs.codemagic.io/getting-started/adding-apps/)
3. حدد `Kkhalid07/harbor-ios` ونوع المشروع **Native iOS**، ثم اختر **Finish: Add application**. يستخدم المشروع ملف YAML الموجود في جذر المستودع.
4. في إعدادات التطبيق، اختر الفرع `feature/performance-settings-overhaul` لفحص الإعداد ثم اضغط **Check for configuration file**. قد يظهر الفرع الافتراضي أولًا في القائمة. [فحص ملف إعداد Codemagic في فرع معين](https://docs.codemagic.io/partials/quickstart/create-yaml-intro/)

## تشغيل البناء وتنزيل الملفات

1. افتح Harbor في Codemagic واضغط **Start new build**.
2. اختر الفرع `feature/performance-settings-overhaul` ثم اختر أحد المسارين.
   - **Harbor Fast Build** يبني نسخة Release، ويغلّفها في IPA، ويصدر تقرير الحجم. هذا المسار مناسب لتجربة التعديلات اليومية ويعمل دون محاكيات أو اختبارات.
   - **Harbor Full Build** يشغّل اختبارات الوحدات والواجهة على iPhone، ويفحص وسائط تشغيل الفيديو المحلية، ويشغّل فحص واجهة iPad. يلتقط واجهة التنقل البديلة عند توفر محاكي iPhone أقدم من iOS 26. يؤرشف التطبيق ويغلّفه بعد نجاح خطوات الاختبار المطلوبة.
3. راجع اسم الفرع والمسار ثم ابدأ التشغيل من نافذة التأكيد. ملف YAML لا يعرّف مشغلات Push أو Pull Request، ويُترك إنشاء أي جدول تلقائي في لوحة الخدمة معطّلًا. [التشغيل اليدوي وإعداد المخرجات](https://docs.codemagic.io/getting-started/yaml/)
4. عند اكتمال التشغيل، افتح صفحة البناء واختر **Artifacts** ثم نزّل `Harbor-unsigned.ipa`. يصدر المسار الكامل نتائج `.xcresult` ولقطات الواجهة وسجلات اختبار التشغيل عندما تكون متاحة. يحتوي سجل التحقق الأول على معرف الالتزام الكامل، ومعمارية الخادم، وإصدارات macOS وXcode وSwift وSDK.
5. الحزمة غير موقّعة، مثل الحزمة التجريبية في GitHub Actions. إنتاجها لا يتطلب حساب Apple Developer مدفوعًا. يلزم توقيع مناسب قبل تثبيتها على iPhone. [بناء iOS دون توقيع في Codemagic](https://docs.codemagic.io/yaml-quick-start/first-signed-build/)

## بيئة البناء والتحقق

- يستخدم المساران Mac mini M2 وXcode 26.3. يتحقق السكربت من ARM64 وiOS SDK 26 قبل البدء. تسرد صورة Codemagic محاكيات iOS 26.1 و26.2. اختبار واجهة التنقل القديمة مرتبط بما هو مثبت على الخادم في وقت التشغيل. [صورة Xcode 26.3](https://docs.codemagic.io/specs-macos/xcode-26-3/)
- تستخدم الخدمتان `.github/scripts/ios-ci.sh` لتثبيت XcodeGen والاعتمادات وإجراء اختبارات المحاكيات وأرشفة التطبيق وتغليفه. يتحقق التغليف من معرّف `site.harbor.ios`، ومعمارية `arm64`، والحد الأدنى iOS 16، وموارد العربية والإنجليزية.
- تبقى تحليلات Firebase معطّلة في حزمة Codemagic عند غياب ملف إعداد Firebase الاختياري. يستمر GitHub Actions في استخدام سره الاختياري الحالي من إعدادات المستودع.
- عند تعذّر بدء البناء، راجع رصيد M2 في الحساب الشخصي والفرع المختار. عند فشل اختبار في المسار الكامل، افتح سجل الخطوة ونتائج الاختبارات المتاحة قبل إعادة المحاولة. يُترك تشغيل المحاكيات والتنزيل والتثبيت الفعلي للتحقق من أول عملية بناء يدوية.