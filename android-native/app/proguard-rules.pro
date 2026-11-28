# kotlinx.serialization: keep generated serializers of the app's @Serializable classes.
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.**
-keepclassmembers @kotlinx.serialization.Serializable class com.ayush8311.habit.** {
    *** Companion;
    kotlinx.serialization.KSerializer serializer(...);
}
-keepclasseswithmembers class com.ayush8311.habit.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.ayush8311.habit.**$$serializer { *; }
# OkHttp's optional platform integrations.
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
# Glance widgets. Glance tells widget types apart by the GlanceAppWidget subclass's
# class name (GlanceAppWidgetManager stores receiver → provider by canonical name).
# R8's class merging once folded TaskWidget into HabitWidget, so both receivers
# mapped to one provider and refreshing habit widgets redrew Tasks widgets as
# Habits widgets. Keep each subclass as its own class with a stable name.
-keep class * extends androidx.glance.appwidget.GlanceAppWidget { <init>(); }
-keep class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver { <init>(); }
