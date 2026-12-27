import '../../core/port/http.dart';
import 'http_policy_provider.dart';
import 'io_http_engine.dart';

HttpEngine createPlatformHttpEngineImpl({
  required HttpPolicyProvider policyProvider,
  int Function()? clock,
}) =>
    IoHttpEngine(policyProvider: policyProvider, clock: clock);
