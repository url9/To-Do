import 'package:flutter_test/flutter_test.dart';
import 'package:todo/services/job_service.dart';

/// Job steps used to be judged by HTTP status alone: any 2xx was "success".
/// ima (and most Chinese OpenAPI gateways) answer HTTP 200 with an envelope
/// such as `{"code":110021,"msg":"rate limited"}`, so a throttled
/// `create_media` counted as done and the chain kept going into `add_knowledge`
/// with empty credentials.
void main() {
  Future<JobService> serviceWith(
    List<Map<String, dynamic>> responses, {
    List<Map<String, dynamic>>? calls,
  }) async {
    var index = 0;
    return JobService(runStep: (pluginId, step) async {
      calls?.add(step);
      final response = responses[index < responses.length ? index : responses.length - 1];
      index++;
      return Map<String, dynamic>.from(response);
    });
  }

  Future<Map<String, dynamic>> runOne(
    JobService service,
    Map<String, dynamic> spec,
  ) async {
    await service.start('p1', spec);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return service.status('p1', spec['id'] as String)!;
  }

  test('okWhen rejects an HTTP 200 envelope with a non-zero code', () async {
    final calls = <Map<String, dynamic>>[];
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":110021,"msg":"rate limited"}'},
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":0,"data":{}}'},
    ], calls: calls);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j1',
      'steps': <dynamic>[
        <String, dynamic>{
          'kind': 'request',
          'okWhen': <String, dynamic>{'path': 'code', 'equals': 0},
        },
      ],
    });

    expect(job['status'], 'error', reason: 'a throttled envelope is a failure');
    expect((job['results'] as List).single['ok'], isFalse);
    expect((job['results'] as List).single['code'], 110021);
  });

  test('okWhen accepts a matching envelope and keeps the chain running', () async {
    final calls = <Map<String, dynamic>>[];
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":0,"data":{"id":"m1"}}'},
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":0}'},
    ], calls: calls);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j2',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
      ],
    });

    expect(job['status'], 'done');
    expect(calls, hasLength(2), reason: 'the chain must not stop early');
    expect((job['results'] as List).map((r) => (r as Map)['code']), <int>[0, 0]);
  });

  test('a failed envelope stops the chain before the next step', () async {
    final calls = <Map<String, dynamic>>[];
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":110010,"msg":"downstream"}'},
    ], calls: calls);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j3',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
        <String, dynamic>{'kind': 'request'},
      ],
    });

    expect(job['status'], 'error');
    expect(calls, hasLength(1), reason: 'create_media failed, add_knowledge must not run');
  });

  test('retry.bodyCodes retries an envelope code and exposes it', () async {
    var attempts = 0;
    final service = JobService(runStep: (pluginId, step) async {
      attempts++;
      return attempts < 3
          ? <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":110021}'}
          : <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":0}'};
    });

    final job = await runOne(service, <String, dynamic>{
      'id': 'j4',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
      ],
      'retry': <String, dynamic>{
        'max': 3,
        'bodyCodes': <int>[110021, 110010],
        'backoffMs': 1,
      },
    });

    expect(attempts, 3);
    expect(job['status'], 'done');
    expect((job['results'] as List).single['code'], 0);
  });

  test('retry.bodyCodes gives up after the attempt budget', () async {
    var attempts = 0;
    final service = JobService(runStep: (pluginId, step) async {
      attempts++;
      return <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":20002}'};
    });

    final job = await runOne(service, <String, dynamic>{
      'id': 'j5',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
      ],
      'retry': <String, dynamic>{'max': 2, 'bodyCodes': <int>[20002]},
    });

    expect(attempts, 3, reason: 'first try + 2 retries');
    expect(job['status'], 'error');
    expect((job['results'] as List).single['code'], 20002);
  });

  test('okWhen reads nested and list paths, and compares non-numbers', () async {
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{
        'ok': true,
        'status': 200,
        'body': '{"data":{"status":"ok"},"items":[{"id":"a"}]}',
      },
    ]);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j6',
      'steps': <dynamic>[
        <String, dynamic>{
          'kind': 'request',
          'okWhen': <String, dynamic>{'path': 'data.status', 'equals': 'ok'},
        },
        <String, dynamic>{
          'kind': 'request',
          'okWhen': <String, dynamic>{'path': 'items.0.id', 'equals': 'a'},
        },
      ],
    });

    expect(job['status'], 'done');
  });

  test('okWhen without equals requires the path to resolve', () async {
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{'ok': true, 'status': 200, 'body': '{"data":null}'},
    ]);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j7',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'data'}},
      ],
    });

    expect(job['status'], 'error');
  });

  test('HTTP status retry keeps working alongside body codes', () async {
    var attempts = 0;
    final service = JobService(runStep: (pluginId, step) async {
      attempts++;
      return attempts == 1
          ? <String, dynamic>{'ok': false, 'status': 503}
          : <String, dynamic>{'ok': true, 'status': 200, 'body': '{"code":0}'};
    });

    final job = await runOne(service, <String, dynamic>{
      'id': 'j8',
      'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
      'retry': <String, dynamic>{'max': 1, 'codes': <int>[503]},
    });

    expect(attempts, 2);
    expect(job['status'], 'done');
  });

  test('a non-JSON body never breaks the envelope judgement', () async {
    final service = await serviceWith(<Map<String, dynamic>>[
      <String, dynamic>{'ok': true, 'status': 200, 'body': 'not json'},
    ]);

    final job = await runOne(service, <String, dynamic>{
      'id': 'j9',
      'steps': <dynamic>[
        <String, dynamic>{'kind': 'request', 'okWhen': <String, dynamic>{'path': 'code', 'equals': 0}},
      ],
    });

    expect(job['status'], 'error');
    expect((job['results'] as List).single.containsKey('code'), isFalse);
  });

  test('readPath resolves maps, lists and missing segments', () {
    const body = <String, dynamic>{
      'code': 0,
      'data': <String, dynamic>{
        'list': <dynamic>[
          <String, dynamic>{'id': 'x'},
        ],
      },
    };
    expect(JobService.readPath(body, 'code'), 0);
    expect(JobService.readPath(body, 'data.list.0.id'), 'x');
    expect(JobService.readPath(body, 'data.list.9.id'), isNull);
    expect(JobService.readPath(body, 'missing.deep'), isNull);
    expect(JobService.readPath(body, ''), body);
  });
}
