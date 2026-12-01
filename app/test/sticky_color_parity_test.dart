import 'package:flutter_test/flutter_test.dart';
import 'package:syncnotes/models/block.dart';
import 'package:syncnotes/ui/block_card.dart';

Block _b(String? color) => Block.fromServer({
      'id': 'x', 'kind': 'message', 'title': '', 'payload': {if (color != null) 'sticky_color': color},
      'parent_id': null, 'viewed_mode': 'per_device', 'viewed_global': false, 'created_at': 0, 'updated_at': 0,
      'created_by': 'd', 'deleted': false, 'seq': 1,
    });

void main() {
  test('sticky colour keys written by older web clients map to App keys', () {
    expect(stickyColorOf(_b('urgent')).key, 'red');
    expect(stickyColorOf(_b('important')).key, 'amber');
    expect(stickyColorOf(_b('memo')).key, 'green');
    expect(stickyColorOf(_b('blue')).key, 'blue');
    expect(stickyColorOf(_b(null)).key, 'default');
    expect(blockPriorityOf(_b('idea')), 2);
  });
}
