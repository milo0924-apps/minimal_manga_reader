# Preserve RoomDatabase generated *_Impl classes and their no-arg constructors.
# Without this rule, AGP 9.x R8 Full Mode strips `WorkDatabase_Impl.<init>()`,
# causing an immediate startup crash inside `WorkManagerInitializer`.
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
    <init>();
}
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.impl.** { *; }
-keep class androidx.work.WorkManagerInitializer { *; }
-keep class androidx.startup.** { *; }

# Preserve all WorkManager Workers and our headless BookshelfUpdateWorker
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * extends androidx.work.CoroutineWorker { *; }
-keep class com.example.minimal_manga_reader.BookshelfUpdateWorker { *; }
-keep class com.example.minimal_manga_reader.BackgroundUpdateHelper { *; }
