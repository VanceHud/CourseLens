import '../../core/port/http.dart';
import 'http_policy_provider.dart';

HttpEngine createPlatformHttpEngineImpl({
  required HttpPolicyProvider policyProvider,
  int Function()? clock,
}) =>
    throw UnsupportedError('当前运行环境不支持 HTTP 传输引擎');
