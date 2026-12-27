import '../../core/port/http.dart';
import 'http_engine_stub.dart'
    if (dart.library.io) 'http_engine_io.dart'
    if (dart.library.js_interop) 'http_engine_web.dart';
import 'http_policy_provider.dart';

export 'http_policy_provider.dart';
export 'relay_http_engine.dart';
export 'worker_gateway_models.dart';
export 'worker_session_http_engine.dart';

/// 根据编译目标创建平台对应的 [HttpEngine]：
/// - Android / iOS / macOS / Windows：`IoHttpEngine`（手工单跳重定向校验）
/// - Web（含 Wasm）：`RelayHttpEngine`（对接无状态转发网关）
HttpEngine createPlatformHttpEngine({
  required HttpPolicyProvider policyProvider,
  int Function()? clock,
}) =>
    createPlatformHttpEngineImpl(
      policyProvider: policyProvider,
      clock: clock,
    );
