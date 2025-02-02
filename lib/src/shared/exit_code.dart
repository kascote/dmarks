/// Exit codes for the application.
enum ExitCode {
  /// Success
  success(0),

  /// General
  general(1),

  /// Usage
  usage(16),

  /// Error
  error(64);

  const ExitCode(this.value);

  /// The integer value of the exit code.
  final int value;
}
