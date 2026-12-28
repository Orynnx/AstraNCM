import 'dart:convert';
import '../models.dart';
import 'library_controller.dart';

/// Undo restores only unchanged queue objects; later edits/exports win.
class EditTransaction {
  final Map<MusicJob, Map<String, dynamic>> before;
  final Map<MusicJob, String> after = {};
  EditTransaction(Iterable<MusicJob> jobs)
    : before = {for (final job in jobs) job: job.toJson()};
  void seal() {
    for (final job in before.keys) {
      after[job] = jsonEncode(job.toJson());
    }
  }

  int undo(LibraryController controller) {
    if (controller.activeRun || controller.importing) return 0;
    var count = 0;
    for (final entry in before.entries) {
      final job = entry.key;
      if (!controller.jobs.contains(job) ||
          jsonEncode(job.toJson()) != after[job]) {
        continue;
      }
      final old = MusicJob.fromJson(entry.value);
      job.tags = old.tags;
      job.coverPath = old.coverPath;
      job.coverRemoved = old.coverRemoved;
      job.clearedTags = old.clearedTags;
      job.status = old.status;
      job.error = old.error;
      job.output = old.output;
      job.warnings = old.warnings;
      count++;
    }
    controller.changed();
    return count;
  }
}
