# تشغيل Build IPA على GitHub Actions

من **Actions → Build IPA → Run workflow** اختر **feature/performance-settings-overhaul** أولًا، ثم اختر **Build Runner**. اختر **full** للاختبارات المعتادة والمحاكيات واللقطات والأرشفة، أو **fast** للأرشفة وإنتاج IPA دون تشغيل المحاكيات. يظهر اسم الخادم المختار في عنوان التشغيل. إذا ظهرت خيارات الفرع الافتراضي فقط في الواجهة، يمكن للمستخدم إرسال التشغيل يدويًا بالـ CLI بعد اختيار الفرع:

    gh workflow run ios.yml --ref feature/performance-settings-overhaul -f runner_image=macos-15-intel -f build_mode=full

يتطلب التشغيل اليدوي وجود ملف السير على الفرع الافتراضي. السير موجود هناك، والتعديلات الخاصة بالمدخلات تبقى على الفرع التجريبي. [آلية التشغيل اليدوي](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

## صور البناء القياسية

| Build Runner | معمارية المضيف | أحدث Xcode 26 في قائمة الصورة عند المراجعة | iPhoneOS SDK |
| --- | --- | --- | --- |
| macos-15، الافتراضي | ARM64 | 26.3 | 26.2 |
| macos-15-intel، البديل الأول عند ازدحام ARM64 | Intel x86_64 | 26.3 | 26.2 |
| macos-26 | ARM64 | 26.6 | 26.5 |
| macos-26-intel | Intel x86_64 | 26.6 | 26.5 |

تظل الإصدارات قابلة للتغيير داخل صور GitHub. يختار السير أحدث نسخة مثبتة من Xcode 26 تحمل iPhoneOS SDK 26 على الخادم الذي تم تخصيصه، ويتحقق من النظام والمعمارية وSDK المحاكي قبل البناء. تذهب تسمية الخادم ومعماريته وإصدار الصورة وmacOS وXcode وSwift والـ SDK إلى سجل الخطوة. صورة xcode-27 متاحة لدى GitHub، لكن قائمتها تنشر Xcode وSDK 27 فقط، لذا بقيت خارج الخيارات الحالية. [الصور القياسية](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) · [macos-15](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md) · [macos-15-intel](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-Readme.md) · [macos-26](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) · [macos-26-intel](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md) · [xcode-27](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)

إذا ألغت GitHub المهمة قبل تخصيص الخادم أو ذكرت ازدحام ARM64، ابدأ تشغيلًا يدويًا جديدًا مع **macos-15-intel**. يشغّل صورة Intel من نفس جيل macOS وXcode، وقد يتأثر بدوره بسعة GitHub. لا تستطيع خطوات السير تبديل الخادم في مرحلة الاصطفاف. تستخدم القائمة خوادم GitHub القياسية.

## متطلبات المشروع والناتج

- التطبيق يستهدف iOS 16 ويُترجم في وضع لغة Swift 5 بأدوات Xcode 26. يستخدم SwiftUI واجهات Liquid Glass لعناصر مدعومة عند iOS 26. Firebase مثبت على 12.17.0 عبر SPM، وملف الحزمة يطلب Swift Tools 6.1. بقي XcodeGen على 2.49.0 وMobileVLCKit على القيد 3.6 عبر CocoaPods. [متطلبات Xcode](https://developer.apple.com/xcode/system-requirements/) · [Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/liquid-glass) · [حزمة Firebase](https://github.com/firebase/firebase-ios-sdk/blob/12.17.0/Package.swift)
- في Full يختار السير محاكي iPhone من أداة simctl باستخدام UDID، وأيضًا iPad عند تشغيل الحزمة الكاملة. تستخدم صور macOS 26 أجهزة iPhone 17 بدل الاعتماد على iPhone 16 Pro المثبت بالاسم في السابق. يبقى اختبار النظام الأقدم عند توفر محاكٍ مناسب. يستعمل النظام UDID نفسه لجمع سجل الاختبار.
- يبقى IPA غير موقّع. الأرشفة تستهدف generic/platform=iOS مع ARCHS=arm64، ويتحقق التغليف من ثنائية التطبيق باستخدام lipo قبل الرفع. تستمر آليات cache والتوقيع الحالي ورفع Harbor-ipa ونتائج الاختبارات واللقطات.