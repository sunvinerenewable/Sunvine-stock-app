# ML Kit discovers its component registrars through the manifest and creates
# them reflectively. Keep the constructors for the scanner and its dependencies.
-keepclassmembers class com.google.mlkit.** implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
}
