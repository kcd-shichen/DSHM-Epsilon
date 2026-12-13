/// Client for `codebuddy --serve`: the REST surface (`/api/v1/*`) and the ACP
/// chat surface (JSON-RPC over SSE), verified against CodeBuddy 2.189.0.
library;

export 'src/acp_transport.dart';
export 'src/carrier.dart';
export 'src/gateway.dart';
export 'src/session.dart';
export 'src/translate.dart';
