import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/l10n/app_localizations.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/services/job_service.dart';
import 'package:todo/services/plugin_manager.dart';
import 'package:todo/services/storage_service.dart';

/// Job metadata must survive a restart, without persisting step specs or
/// response bodies, and an interrupted chain must be resumable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});

  group('exportState / restore', () {
    test('persists metadata only: no step specs, no result bodies', () async {
      final service = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{
          'ok': true,
          'status': 200,
          'code': 0,
          'body': '{"secret":"note contents"}',
          'headers': <String, String>{'x-trace': '1'},
        };
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j1',
        'steps': <dynamic>[
          <String, dynamic>{
            'kind': 'request',
            'url': 'https://api.example.com/x',
            'headers': <String, String>{'authorization': 'Bearer nope'},
          },
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final exported = service.exportState();
      final encoded = jsonEncode(exported);
      expect(encoded, isNot(contains('note contents')));
      expect(encoded, isNot(contains('Bearer nope')));
      expect(encoded, isNot(contains('x-trace')));

      final job = ((exported['p1'] as Map)['j1'] as Map);
      expect(job['status'], 'done');
      expect(job['total'], 1);
      expect((job['results'] as List).single, <String, dynamic>{
        'ok': true,
        'status': 200,
        'code': 0,
      });
    });

    test('a job that was still running comes back as interrupted', () async {
      final service = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j1',
        'steps': <dynamic>[
          <String, dynamic>{'kind': 'request'},
          <String, dynamic>{'kind': 'request'},
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Simulate a kill mid-chain: the persisted copy still says `running`
      // and holds one completed step.
      final exported = jsonDecode(jsonEncode(service.exportState())) as Map<String, dynamic>;
      final persisted = (exported['p1'] as Map)['j1'] as Map<String, dynamic>;
      persisted['status'] = 'running';
      persisted['step'] = 1;
      persisted['results'] = <dynamic>[
        <String, dynamic>{'ok': true, 'status': 200},
      ];

      final revived = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      revived.restore(exported);

      final job = revived.status('p1', 'j1')!;
      expect(job['status'], 'interrupted');
      expect(job['step'], 1);
      expect((job['results'] as List), hasLength(1));
      expect(revived.list('p1'), hasLength(1));
    });

    test('restore ignores malformed buckets and clears previous state', () async {
      final service = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{'ok': true};
      });
      service.restore(<String, dynamic>{
        'p1': <String, dynamic>{
          'good': <String, dynamic>{'id': 'good', 'status': 'done'},
          'bad': 'not a map',
        },
        'p2': 'not a bucket',
      });
      expect(service.list('p1'), hasLength(1));
      expect(service.list('p2'), isEmpty);

      service.restore(<String, dynamic>{});
      expect(service.list('p1'), isEmpty);
    });
  });

  group('resume', () {
    test('continues after the steps that already produced a result', () async {
      final ran = <String>[];
      final service = JobService(runStep: (pluginId, step) async {
        ran.add('${step['name']}');
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      service.restore(<String, dynamic>{
        'p1': <String, dynamic>{
          'j1': <String, dynamic>{
            'id': 'j1',
            'status': 'interrupted',
            'step': 1,
            'total': 3,
            'updatedAt': 0,
            'results': <dynamic>[
              <String, dynamic>{'ok': true, 'status': 200},
            ],
          },
        },
      });

      final receipt = await service.resume('p1', 'j1', <String, dynamic>{
        'steps': <dynamic>[
          <String, dynamic>{'name': 'one'},
          <String, dynamic>{'name': 'two'},
          <String, dynamic>{'name': 'three'},
        ],
      });
      expect(receipt, <String, dynamic>{'id': 'j1', 'total': 3, 'resumeFrom': 1});

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ran, <String>['two', 'three']);
      final job = service.status('p1', 'j1')!;
      expect(job['status'], 'done');
      expect((job['results'] as List), hasLength(3));
    });

    test('resumes a failed job from the failed step', () async {
      var calls = 0;
      final service = JobService(runStep: (pluginId, step) async {
        calls++;
        return <String, dynamic>{'ok': calls > 1, 'status': 200};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j1',
        'steps': <dynamic>[
          <String, dynamic>{'kind': 'request'},
          <String, dynamic>{'kind': 'request'},
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.status('p1', 'j1')!['status'], 'error');
      expect(calls, 1);

      await service.resume('p1', 'j1', <String, dynamic>{
        'steps': <dynamic>[
          <String, dynamic>{'kind': 'request'},
          <String, dynamic>{'kind': 'request'},
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.status('p1', 'j1')!['status'], 'done');
      expect(calls, 3);
    });

    test('refuses unknown, running, finished and short specs', () async {
      final gate = Completer<void>();
      var held = true;
      final service = JobService(runStep: (pluginId, step) async {
        if (held) await gate.future;
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      expect(
        await service.resume('p1', 'missing', <String, dynamic>{'steps': <dynamic>[<String, dynamic>{}]}),
        <String, dynamic>{'error': 'unknown job id'},
      );

      await service.start('p1', <String, dynamic>{
        'id': 'running',
        'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
      });
      expect(
        (await service.resume('p1', 'running', <String, dynamic>{
          'steps': <dynamic>[<String, dynamic>{}, <String, dynamic>{}],
        }))['error'],
        'job is running',
      );

      held = false;
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        (await service.resume('p1', 'running', <String, dynamic>{
          'steps': <dynamic>[<String, dynamic>{}, <String, dynamic>{}],
        }))['error'],
        'job already finished',
      );

      service.restore(<String, dynamic>{
        'p1': <String, dynamic>{
          'j2': <String, dynamic>{
            'id': 'j2',
            'status': 'interrupted',
            'results': <dynamic>[
              <String, dynamic>{'ok': true},
              <String, dynamic>{'ok': true},
            ],
          },
        },
      });
      expect(
        (await service.resume('p1', 'j2', <String, dynamic>{
          'steps': <dynamic>[<String, dynamic>{}, <String, dynamic>{}],
        }))['error'],
        'step count mismatch',
      );
    });

    test('resume clears a pending cancellation', () async {
      final gate = Completer<void>();
      var held = true;
      final service = JobService(runStep: (pluginId, step) async {
        if (held) await gate.future;
        return <String, dynamic>{'ok': true, 'status': 200};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'j1',
        'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
      });
      expect(service.cancel('p1', 'j1'), isTrue);
      held = false;
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.status('p1', 'j1')!['status'], 'cancelled');

      await service.resume('p1', 'j1', <String, dynamic>{
        'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.status('p1', 'j1')!['status'], 'done');
    });

    test('a job may opt out of host notifications and resume may flip it',
        () async {
      final service = JobService(runStep: (pluginId, step) async {
        return <String, dynamic>{'ok': false, 'status': 500};
      });
      await service.start('p1', <String, dynamic>{
        'id': 'quiet',
        'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
        'notify': false,
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.status('p1', 'quiet')!['notify'], isFalse);
      expect(
        ((service.exportState()['p1'] as Map)['quiet'] as Map)['notify'],
        isFalse,
      );

      await service.resume('p1', 'quiet', <String, dynamic>{
        'steps': <dynamic>[<String, dynamic>{'kind': 'request'}],
        'notify': true,
      });
      expect(service.status('p1', 'quiet')!['notify'], isTrue);
    });
  });

  group('job notification strings', () {
    test('both locales carry the job titles and the progress line', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final zh = lookupAppLocalizations(const Locale('zh'));
      expect(en.jobCompleteTitle, isNotEmpty);
      expect(en.jobFailedTitle, isNotEmpty);
      expect(en.jobStepsProgress('1', '3'), '1/3 steps');
      expect(zh.jobCompleteTitle, isNot(en.jobCompleteTitle));
      expect(zh.jobStepsProgress('1', '3'), isNot(en.jobStepsProgress('1', '3')));
    });
  });

  group('AppState restores persisted jobs', () {
    test('a job from a previous launch is visible and interrupted', () async {
      final probe = AppState(
        storage: StorageService(key: 'job_persist_state'),
        jobStorage: StorageService(key: 'job_persist_jobs'),
        pluginManager: PluginManager(),
      );
      await probe.load();
      final pluginId = probe.plugins.first.manifest.id;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'job_persist_jobs',
        jsonEncode(<String, dynamic>{
          'jobs': <String, dynamic>{
            pluginId: <String, dynamic>{
              'kb-upload-1': <String, dynamic>{
                'id': 'kb-upload-1',
                'status': 'running',
                'step': 1,
                'total': 3,
                'error': null,
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
                'results': <dynamic>[
                  <String, dynamic>{'ok': true, 'status': 200},
                ],
              },
            },
          },
        }),
      );

      final state = AppState(
        storage: StorageService(key: 'job_persist_state'),
        jobStorage: StorageService(key: 'job_persist_jobs'),
        pluginManager: PluginManager(),
      );
      await state.load();

      final jobs = (state.pluginSnapshot()['jobs'] as Map)[pluginId] as List;
      final job = jobs.single as Map;
      expect(job['id'], 'kb-upload-1');
      expect(job['status'], 'interrupted');
      expect((job['results'] as List), hasLength(1));
      // Nothing leaked into the ordinary app-state document.
      expect(prefs.getString('job_persist_state') ?? '', isNot(contains('kb-upload-1')));
    });
  });
}
