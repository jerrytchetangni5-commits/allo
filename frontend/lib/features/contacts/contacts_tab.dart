import 'package:material_ui/material_ui.dart';

class ContactsTab extends StatelessWidget {
  const ContactsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.contacts_outlined, size: 56),
          SizedBox(height: 8),
          Text('Contacts — étape 5'),
        ],
      ),
    );
  }
}
