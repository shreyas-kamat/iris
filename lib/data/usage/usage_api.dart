/// The hermes-iris plugin's usage route (`GET /api/plugins/iris/usage`), which answers from the sampler's history,
/// with the run-out forecast. Takes `?profile=`; the default profile is left out, as the other routes do.
library;

import '../../core/failure.dart';
import '../../core/result.dart';
import '../net/api_client.dart';
import 'usage_models.dart';

/// An interface so tests and the Android service can stand in for the route.
// ignore: one_member_abstracts
abstract interface class UsageApi {
  Future<Result<UsageReport>> report();
}

final class DashboardUsageApi implements UsageApi {
  DashboardUsageApi(this._client, {this.profile = 'default'});

  final ApiClient _client;
  final String profile;

  static const _path = '/api/plugins/iris/usage';

  @override
  Future<Result<UsageReport>> report() async =>
      (await _client.get(
        _path,
        query: profile == 'default' ? null : {'profile': profile},
      )).flatMap((body) {
        final report = UsageReport.fromJson(body);
        return report == null
            ? const Err(
                IrisFailure.malformed(message: 'No usage in the response'),
              )
            : Ok(report);
      });
}
