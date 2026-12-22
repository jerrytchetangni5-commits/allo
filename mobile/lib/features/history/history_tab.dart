import 'package:material_ui/material_ui.dart';

class HistoryTab extends StatelessWidget {
  const HistoryTab({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history, size: 56),
          SizedBox(height: 8),
          Text('Historique des appels — étape 4/5'),
        ],
      ),
    );
  }
}
