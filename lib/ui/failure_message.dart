class FailureMessage {
  final String title;
  final String suggestion;
  final bool changeFolder;
  const FailureMessage(
    this.title,
    this.suggestion, {
    this.changeFolder = false,
  });
}

FailureMessage explainFailure(String? detail, {bool importing = false}) {
  final value = (detail ?? '').toLowerCase();
  if (RegExp(r'空间|no space|disk full|enospc').hasMatch(value)) {
    return const FailureMessage('存储空间不足', '清理空间或更改保存位置后重试', changeFolder: true);
  }
  if (RegExp(r'占用|sharing violation|being used').hasMatch(value)) {
    return const FailureMessage('文件被其他程序占用', '关闭该程序后重试');
  }
  if (RegExp(
    r'权限|无法保存|permission|access.*denied|read.only|securityexception',
  ).hasMatch(value)) {
    return const FailureMessage('无法写入保存位置', '请更改保存位置', changeFolder: true);
  }
  if (value.contains('不是有效的 ncm')) {
    return const FailureMessage('不是有效的 NCM 文件', '可能已损坏，或只是改了扩展名');
  }
  if (value.contains('输出') &&
      (value.contains('校验') || value.contains('时长异常'))) {
    return const FailureMessage('导出校验未通过，文件未保存', '可重试，或改用「原始音质」');
  }
  if (RegExp(r'找不到|不存在|no such file|cannot find|not found').hasMatch(value)) {
    return const FailureMessage('找不到原文件', '文件可能已被移动，请重新添加');
  }
  if (RegExp(r'不支持|不是有效|没有音轨|文件为空').hasMatch(value)) {
    return const FailureMessage('无法识别的音频文件', '支持 NCM、MP3、FLAC、M4A、WAV');
  }
  if (RegExp(
    r'损坏|不完整|截断|校验|密钥|无效|invalid|corrupt|decode|音频数据',
  ).hasMatch(value)) {
    return const FailureMessage('文件可能不完整或已损坏', '请重新获取原文件后再添加');
  }
  return FailureMessage(
    importing ? '无法读取文件' : '转码失败',
    importing ? '请确认文件可以打开' : '可重试，或改用「原始音质」',
  );
}
