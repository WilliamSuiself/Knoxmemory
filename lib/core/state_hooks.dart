DateTime lastWrite = DateTime.fromMillisecondsSinceEpoch(0);
void markLocalWrite() => lastWrite = DateTime.now();
