import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/selection/shared.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a collapsed block owns hits until its child is mounted', (
    tester,
  ) async {
    final child = paragraphNode(text: 'Child');
    final parent = paragraphNode(text: 'Title', children: [child]);
    final editor =
        EditorState(document: Document(root: pageNode(children: [parent])));
    addTearDown(editor.dispose);

    Widget block({required bool expanded}) => Center(
          child: SizedBox(
            key: parent.key,
            width: 200,
            height: 100,
            child: expanded ? SizedBox.expand(key: child.key) : null,
          ),
        );

    await tester.pumpWidget(block(expanded: false));
    final point = tester.getCenter(find.byKey(parent.key));
    expect(editor.getNodeInOffset([parent], point, 0, 0), same(parent));

    await tester.pumpWidget(block(expanded: true));
    expect(editor.getNodeInOffset([parent], point, 0, 0), same(child));
  });
}
