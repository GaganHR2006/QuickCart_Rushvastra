// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:quickcart/core/errors/app_exception.dart';
import 'package:quickcart/features/addresses/data/supabase_address_repository.dart';
import 'package:quickcart/features/addresses/domain/address.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockGoTrueClient extends Mock implements GoTrueClient {}

class FakeUser extends Fake implements User {
  @override
  String get id => 'user-123';
}

class FakeSupabaseClient extends Fake implements SupabaseClient {
  FakeSupabaseClient(this._auth, http.Client httpClient)
      : _inner = SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          httpClient: httpClient,
          authOptions: const FlutterAuthClientOptions(
            localStorage: EmptyLocalStorage(),
            autoRefreshToken: false,
          ),
        );

  final GoTrueClient _auth;
  final SupabaseClient _inner;

  @override
  GoTrueClient get auth => _auth;

  @override
  SupabaseQueryBuilder from(String table) => _inner.from(table);
}

Map<String, dynamic> _addressJson({
  required String id,
  required bool isDefault,
}) {
  return <String, dynamic>{
    'id': id,
    'user_id': 'user-123',
    'label': 'Home',
    'recipient_name': 'Aarav',
    'phone': '+919876543210',
    'house_details': 'Flat 101',
    'street': '12th Main',
    'locality': 'Indiranagar',
    'city': 'Bengaluru',
    'state': 'Karnataka',
    'postal_code': '560038',
    'latitude': null,
    'longitude': null,
    'delivery_instructions': null,
    'is_default': isDefault,
  };
}

const _draft = AddressDraft(
  label: 'Work',
  recipientName: 'Aarav',
  phone: '+919876543210',
  houseDetails: 'Floor 3',
  street: '80 Feet Rd',
  locality: 'Koramangala',
  city: 'Bengaluru',
  state: 'Karnataka',
  postalCode: '560034',
  isDefault: true,
);

void main() {
  late MockGoTrueClient mockAuth;

  setUp(() {
    mockAuth = MockGoTrueClient();
    when(() => mockAuth.currentUser).thenReturn(FakeUser());
  });

  SupabaseAddressRepository buildRepo(
    Future<http.Response> Function(http.Request) handler,
  ) {
    return SupabaseAddressRepository(
      FakeSupabaseClient(
        mockAuth,
        MockClient((req) async {
          final res = await handler(req);
          return http.Response(
            res.body,
            res.statusCode,
            request: req,
            headers: {
              'content-type': 'application/json; charset=utf-8',
              ...res.headers,
            },
          );
        }),
      ),
    );
  }

  group('SupabaseAddressRepository compensation & defaults', () {
    test('attempts restore and preserves original error when clearing previous default fails',
        () async {
      final calls = <String>[];
      final repo = buildRepo((request) async {
        final body = request.body;
        calls.add('${request.method} ${request.url.query} $body');

        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([_addressJson(id: 'addr-old', isDefault: true)]),
            200,
          );
        }
        if (request.method == 'PATCH' && body.contains('"is_default":false')) {
          return http.Response(
            jsonEncode({'code': '42501', 'message': 'permission denied'}),
            403,
          );
        }
        if (request.method == 'PATCH' && body.contains('"is_default":true')) {
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        return http.Response('unexpected', 500);
      });

      await expectLater(
        () => repo.addAddress(_draft),
        throwsA(isA<PermissionFailure>()),
      );
      expect(
        calls.any((c) => c.contains('PATCH') && c.contains('"is_default":true')),
        isTrue,
      );
    });

    test('restores previous default and preserves original error when insert fails after clearing',
        () async {
      var restored = false;
      final repo = buildRepo((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([_addressJson(id: 'addr-old', isDefault: true)]),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.body.contains('"is_default":false')) {
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        if (request.method == 'POST') {
          return http.Response(
            jsonEncode({'code': '23505', 'message': 'conflict'}),
            409,
          );
        }
        if (request.method == 'PATCH' &&
            request.body.contains('"is_default":true')) {
          restored = true;
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        return http.Response('unexpected', 500);
      });

      await expectLater(
        () => repo.addAddress(_draft),
        throwsA(isA<ConflictFailure>()),
      );
      expect(restored, isTrue);
    });

    test('reports both original and restoration failures when restoration fails',
        () async {
      final repo = buildRepo((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({'id': 'addr-old'}),
            200,
          );
        }
        if (request.method == 'PATCH' &&
            request.body.contains('"is_default":false')) {
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        if (request.method == 'PATCH' &&
            request.url.query.contains('id=eq.addr-new') &&
            request.body.contains('"is_default":true')) {
          return http.Response(
            jsonEncode({'code': '23505', 'message': 'target update failed'}),
            409,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.query.contains('id=eq.addr-old') &&
            request.body.contains('"is_default":true')) {
          return http.Response(
            jsonEncode({'code': '42501', 'message': 'restore denied'}),
            403,
          );
        }
        return http.Response('unexpected', 500);
      });

      await expectLater(
        () => repo.setDefaultAddress('addr-new'),
        throwsA(
          isA<UnexpectedFailure>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('A conflicting record already exists.'),
              contains('Additionally, restoring your previous default address failed:'),
            ),
          ),
        ),
      );
    });

    test('restores previous default when target address does not exist',
        () async {
      var restored = false;
      final repo = buildRepo((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        if (request.method == 'PATCH' &&
            request.body.contains('"is_default":false')) {
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        if (request.method == 'PATCH' &&
            request.url.query.contains('id=eq.missing-id')) {
          // PostgREST .single() 0-row response (PGRST116)
          return http.Response(
            jsonEncode({
              'code': 'PGRST116',
              'details': 'The result contains 0 rows',
              'message': 'JSON object requested, multiple (or no) rows returned',
            }),
            406,
          );
        }
        if (request.method == 'PATCH' &&
            request.url.query.contains('id=eq.addr-old') &&
            request.body.contains('"is_default":true')) {
          restored = true;
          return http.Response(jsonEncode({'id': 'addr-old'}), 200);
        }
        return http.Response('unexpected', 500);
      });

      await expectLater(
        () => repo.setDefaultAddress('missing-id'),
        throwsA(isA<UnexpectedFailure>()),
      );
      expect(restored, isTrue);
    });

    test('does not attempt restoration when there was no previous default',
        () async {
      var restoreCalled = false;
      final repo = buildRepo((request) async {
        if (request.method == 'GET') {
          return http.Response('null', 200);
        }
        if (request.method == 'PATCH' &&
            request.url.query.contains('id=eq.missing-id')) {
          return http.Response(
            jsonEncode({'code': 'PGRST116', 'message': '0 rows'}),
            406,
          );
        }
        if (request.method == 'PATCH') {
          restoreCalled = true;
        }
        return http.Response('unexpected', 500);
      });

      await expectLater(
        () => repo.setDefaultAddress('missing-id'),
        throwsA(isA<UnexpectedFailure>()),
      );
      expect(restoreCalled, isFalse);
    });

    test('deleteAddress deletes only target address without promoting another',
        () async {
      final methods = <String>[];
      final repo = buildRepo((request) async {
        methods.add(request.method);
        if (request.method == 'DELETE') {
          return http.Response('', 204);
        }
        return http.Response('unexpected', 500);
      });

      await repo.deleteAddress('addr-old');
      expect(methods, ['DELETE']);
    });
  });
}
