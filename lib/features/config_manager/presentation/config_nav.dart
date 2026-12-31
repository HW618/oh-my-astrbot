String configReturnPath(String? from) {
  switch (from) {
    case 'settings':
      return '/settings';
    case 'ops':
      return '/ops?tab=plugin';
    case 'config-manager':
    default:
      return '/config-manager';
  }
}

String configFromQuery(String? from) {
  if (from == 'settings' || from == 'ops' || from == 'config-manager') {
    return from!;
  }
  return 'config-manager';
}
