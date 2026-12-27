import '../../core/port/http.dart';
import 'http_policy_provider.dart';
import 'relay_http_engine.dart';

HttpEngine createPlatformHttpEngineImpl({
  required HttpPolicyProvider policyProvider,
  int Function()? clock,
}) =>
    RelayHttpEngine(policyProvider: policyProvider, clock: clock);
