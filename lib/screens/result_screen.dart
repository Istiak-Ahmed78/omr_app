import 'dart:io';
import 'package:flutter/material.dart';
import '../omr_processor.dart';

class ResultScreen extends StatelessWidget {
  final OmrResult result;

  const ResultScreen({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final letters = ['A', 'B', 'C', 'D', 'E'];

    return Scaffold(
      appBar: AppBar(
        title: const Text('OMR Grading Result'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Score Card
            Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(
                      '${result.score.toStringAsFixed(1)}%',
                      style: Theme.of(context).textTheme.displayLarge?.copyWith(
                            color: result.score >= 80 ? Colors.green : Colors.orange,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${result.correct} / ${result.totalQuestions} correct',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: result.score / 100,
                      minHeight: 10,
                      backgroundColor: Colors.grey.shade300,
                      color: result.score >= 80 ? Colors.green : Colors.orange,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Per-question breakdown
            Text('Answer Breakdown', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ...List.generate(result.totalQuestions, (q) {
              final user = result.userAnswers[q];
              final correctIdx = kAnswerKey[q] ?? 0;
              final userLetter = user >= 0 ? letters[user] : '—';
              final correctLetter = letters[correctIdx];

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: result.isCorrect[q] ? Colors.green : Colors.red,
                    child: Text('${q + 1}', style: const TextStyle(color: Colors.white)),
                  ),
                  title: Text('Question ${q + 1}'),
                  subtitle: Text(
                    'Your answer: $userLetter   |   Correct: $correctLetter',
                  ),
                  trailing: Icon(
                    result.isCorrect[q] ? Icons.check_circle : Icons.cancel,
                    color: result.isCorrect[q] ? Colors.green : Colors.red,
                  ),
                ),
              );
            }),

            const SizedBox(height: 24),

            // Annotated image
            Text('Processed Sheet (annotated)', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                File(result.processedImagePath),
                fit: BoxFit.contain,
              ),
            ),

            const SizedBox(height: 32),

            ElevatedButton.icon(
              icon: const Icon(Icons.camera_alt),
              label: const Text('Scan Another Sheet'),
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
          ],
        ),
      ),
    );
  }
}
