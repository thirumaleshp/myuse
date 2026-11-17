/// The plugin's only Dart surface is its channel; MyUse's `AndroidCollector`
/// talks to it directly.
library;

/// Name of the method channel the Android side registers on every engine.
const myuseUsageChannel = 'myuse/usage';
