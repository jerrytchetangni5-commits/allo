import 'package:material_ui/material_ui.dart';

class ChatsTab extends StatelessWidget {
  const ChatsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.chat_bubble_outline, size: 56),
          SizedBox(height: 8),
          Text('Chats — étape 5'),
        ],
      ),
    );
  }
}
