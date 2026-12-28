import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Atomic same-volume move with replace-existing deliberately disabled.
/// Returns 0 on success, otherwise the Windows error code.
int moveWithoutReplacing(String source, String destination) {
  final from = source.toNativeUtf16();
  final to = destination.toNativeUtf16();
  try {
    if (MoveFileEx(from, to, MOVEFILE_WRITE_THROUGH) != 0) return 0;
    final error = GetLastError();
    return error == 0 ? -1 : error;
  } finally {
    calloc.free(from);
    calloc.free(to);
  }
}
