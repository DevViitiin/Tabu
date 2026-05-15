# ═══════════════════════════════════════════════════════════════════════════════
# PROGUARD RULES PARA FLUTTER + FIREBASE + PROVIDER + PLAY CORE
# ═══════════════════════════════════════════════════════════════════════════════

# Flutter Wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }

# ═══════════════════════════════════════════════════════════════════════════════
# PLAY CORE / DEFERRED COMPONENTS (FIXES R8 ERROR)
# ═══════════════════════════════════════════════════════════════════════════════
-keep class com.google.android.play.core.** { *; }
-keep class io.flutter.embedding.engine.deferredcomponents.** { *; }
-keep class io.flutter.embedding.android.FlutterPlayStoreSplitApplication { *; }
-dontwarn com.google.android.play.core.**

# Firebase
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn io.grpc.**

# Provider (ChangeNotifier)
-keep class ** extends androidx.lifecycle.ViewModel { *; }
-keepnames class * extends org.bukkit.craftbukkit.** { *; }
-keep class * implements android.view.View.OnClickListener { public void onClick(...); }

# Reflexão (comum em apps Flutter)
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes SourceFile,LineNumberTable
-keep class * extends java.util.ListResourceBundle {
    protected Object[][] getContents();
}

# Reactive Programming (se usar Stream/Rx)
-keep class * implements java.io.Serializable { *; }
-keepclassmembers class * implements java.io.Serializable {
    static final long serialVersionUID;
    private static final java.io.ObjectStreamField[] serialPersistentFields;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# Dart/Flutter JSON Serialization
-keepattributes EnclosingMethod
-keepclasseswithmembernames class * {
    @Retrofit.* <methods>;
}