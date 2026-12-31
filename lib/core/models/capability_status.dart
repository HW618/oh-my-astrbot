/// Shared capability probe result for config management and model refresh.
enum CapabilityStatus {
  available,
  forbidden,
  unsupported,
  unknown,
  empty,
}

CapabilityStatus capabilityFromStatusCode(int? statusCode) {
  if (statusCode == null) {
    return CapabilityStatus.unknown;
  }
  if (statusCode >= 200 && statusCode < 300) {
    return CapabilityStatus.available;
  }
  if (statusCode == 403) {
    return CapabilityStatus.forbidden;
  }
  if (statusCode == 404 || statusCode == 405) {
    return CapabilityStatus.unsupported;
  }
  return CapabilityStatus.unknown;
}

String capabilityMessage(CapabilityStatus status, {String? detail}) {
  switch (status) {
    case CapabilityStatus.available:
      return detail ?? '';
    case CapabilityStatus.forbidden:
      return '当前登录态无权读取/编辑配置。';
    case CapabilityStatus.unsupported:
      return '当前实例版本不支持该接口，请升级到 AstrBot 4.30.5 或更新版本。';
    case CapabilityStatus.unknown:
      return detail ?? '暂时无法读取配置，请重试。';
    case CapabilityStatus.empty:
      return detail ?? '当前没有可显示的配置。';
  }
}
