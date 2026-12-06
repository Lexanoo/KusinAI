# Release builds shrink and rename the app's code (R8). Code that Dart calls by name through JNI
# looks unused to R8, so it gets removed or renamed and the call fails at runtime.
#
# shared_preferences_android 2.5+ reaches its Android side through JNI, calling Kotlin suspend
# functions by signatures that name Kotlin runtime types (Continuation, Result...). Without these
# rules the release APK can't open the phone's storage (NoSuchMethodError /
# ClassNotFoundException in SharedPreferences), so saved recipes, dishes cooked (badges) and the
# profile photo were lost every time the app closed.
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keep class com.github.dart_lang.jni.** { *; }
-keep class kotlin.** { *; }
-keep class kotlinx.coroutines.** { *; }
