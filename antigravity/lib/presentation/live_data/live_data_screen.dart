import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../home/widgets/live_data_section.dart';

class LiveDataScreen extends StatelessWidget {
  const LiveDataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Data Analysis'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
      ),
      body: const SingleChildScrollView(
        child: ContentFrame.wide(
          verticalPadding: AppTheme.spacingM,
          child: LiveDataSection(),
        ),
      ),
    );
  }
}
