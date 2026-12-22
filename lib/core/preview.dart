/// True only in design preview builds
/// (`flutter build web --dart-define=PULPIT_PREVIEW=true`): they act as
/// signed in and use sample data so every screen can be checked without a
/// backend. Release builds never set this flag.
const bool kPulpitPreview = bool.fromEnvironment('PULPIT_PREVIEW');
