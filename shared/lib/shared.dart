/// Shared library for SIM-ANTRE.
///
/// Contains models, protocol, utilities, and TTS text helpers
/// used by both server and client.
library shared;

// Models
export 'models/enums.dart';
export 'models/service.dart';
export 'models/counter.dart';
export 'models/ticket.dart';
export 'models/config.dart';
export 'models/queue_state.dart';

// Protocol
export 'protocol/ws_messages.dart';

// TTS
export 'tts/tts_text.dart';

// Utils
export 'utils/wib_time.dart';
