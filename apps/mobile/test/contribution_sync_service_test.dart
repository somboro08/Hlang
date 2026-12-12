import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/contribution/contribution_sync_service.dart';

void main() {
  group('ContributionSyncService', () {
    test('generates canonical random UUIDs for idempotent uploads', () {
      final first = ContributionSyncService.newUploadId();
      final second = ContributionSyncService.newUploadId();
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(uuid.hasMatch(first), isTrue);
      expect(uuid.hasMatch(second), isTrue);
      expect(first, isNot(second));
    });

    test('rejects non-HTTPS signed upload URLs', () {
      expect(
        () => AudioUploadTicket.fromJson({
          'upload_id': '00000000-0000-4000-8000-000000000001',
          'audio_contribution_id': '00000000-0000-4000-8000-000000000002',
          'upload_url': 'http://attacker.invalid/upload',
          'content_type': 'audio/wav',
        }),
        throwsFormatException,
      );
    });

    test('accepts a server-confirmed upload without a new signed URL', () {
      final ticket = AudioUploadTicket.fromJson({
        'upload_id': '00000000-0000-4000-8000-000000000001',
        'audio_contribution_id': '00000000-0000-4000-8000-000000000002',
        'upload_url': '',
        'content_type': 'audio/wav',
        'already_uploaded': true,
      });
      expect(ticket.alreadyUploaded, isTrue);
      expect(ticket.uploadUrl, isEmpty);
    });

    test('parses a valid signed upload ticket', () {
      final ticket = AudioUploadTicket.fromJson({
        'upload_id': '00000000-0000-4000-8000-000000000001',
        'audio_contribution_id': '00000000-0000-4000-8000-000000000002',
        'upload_url': 'https://project.supabase.co/storage/v1/object/upload/sign/private/a.wav?token=opaque',
        'content_type': 'audio/wav',
      });
      expect(ticket.uploadId, '00000000-0000-4000-8000-000000000001');
      expect(ticket.contentType, 'audio/wav');
    });
  });
}
