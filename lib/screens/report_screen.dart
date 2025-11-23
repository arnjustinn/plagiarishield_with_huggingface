import 'package:flutter/material.dart';
// Corrected package imports
import 'package:plagiarishield_sim/storage/history_storage.dart';
import 'package:plagiarishield_sim/storage/credential_storage.dart';
import 'package:plagiarishield_sim/storage/uuid.dart';
import '../models/history_entry.dart';
import '../services/api_service.dart'; // Import ang totoong API service
import 'dart:convert'; // Para sa jsonEncode
import 'package:url_launcher/url_launcher.dart'; // <-- DAGDAG PARA SA LINKS

/// Screen that generates and displays a plagiarism report
class ReportScreen extends StatefulWidget {
  final String content; // The submitted text content to analyze
  final bool isFromHistory; // Flag if report is opened from history

  // -----------------------------------------------------------------
  // BINAGO: Ito ay isa na ngayong List<dynamic> (ang buong API response)
  // -----------------------------------------------------------------
  final List<dynamic>? historyDataJson; // Previous saved report data (List)

  const ReportScreen({
    Key? key,
    required this.content,
    this.isFromHistory = false,
    this.historyDataJson,
  }) : super(key: key);

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  // Report-related variables
  List<InlineSpan> spans = []; // Hindi na 'late'
  int totalSentences = 0;
  int plagiarizedSentences = 0;
  double plagiarismPercentage = 0.0;
  String aiExplanation = '';
  bool _loading = true;
  String _errorMessage = ''; // Para sa error handling
  List<Map<String, dynamic>> _googleSources = []; // <-- BAGO: Para sa sources

  // -----------------------------------------------------------------
  // ITO ANG AYOS: Gumawa ng instance ng ApiService
  // -----------------------------------------------------------------
  final ApiService _apiService = ApiService();

  @override
  void initState() {
    super.initState();
    _prepareReport(); // Start preparing report
  }

  /// Helper function to launch URL
  Future<void> _launchURL(String url) async {
    final Uri uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      print('Could not launch $url');
      // Opcional: magpakita ng SnackBar error
    }
  }

  /// Prepares plagiarism report (fresh or from history)
  Future<void> _prepareReport() async {
    try {
      List<dynamic> apiResponse;

      // 🟩 Case 1: Fresh plagiarism detection (Tawagin ang API)
      if (!widget.isFromHistory) {
        // -----------------------------------------------------------------
        // ITO ANG AYOS: Gamitin ang instance variable na `_apiService`
        // -----------------------------------------------------------------
        apiResponse = await _apiService.checkPlagiarism(widget.content);
        if (apiResponse.isEmpty && mounted) {
          setState(() {
            _loading = false;
            _errorMessage =
                "Could not process text. The API returned an empty result.";
          });
          return;
        }
        await _saveToHistory(apiResponse);
      }
      // 🟨 Case 2: Load from saved history
      else {
        if (widget.historyDataJson == null || widget.historyDataJson!.isEmpty) {
          throw Exception("History data is empty or null.");
        }
        apiResponse = widget.historyDataJson!;
      }

      // -----------------------------------------------------------------
      // BAGONG LOGIC: I-proseso ang listahan ng results
      // -----------------------------------------------------------------
      _processApiResponse(apiResponse);
    } catch (e) {
      // BAGO: Mag-print ng error para mas madali i-debug
      print("Error sa _prepareReport: ${e.toString()}");
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  /// Helper function para i-save ang bagong report sa history
  Future<void> _saveToHistory(List<dynamic> apiResponse) async {
    final userId = await CredentialService.instance.getActiveUserId();
    if (userId == null) return;

    // Kalkulahin ang summary mula sa API response
    int total = apiResponse.length;
    int plagCount =
        apiResponse.where((res) => res['label'] != 'Original').length;
    double percent = (total == 0) ? 0.0 : (plagCount / total) * 100;

    final newReportId = UuidHelper.generate();
    final entry = HistoryEntry(
      reportId: newReportId,
      userId: userId,
      source: widget.content, // Ang buong text na sinubmit
      summary:
          'Plagiarism: ${percent.toStringAsFixed(1)}% ($plagCount/$total sentences)',
      timestamp: DateTime.now().toIso8601String(),
      apiResponse: apiResponse, // I-save ang buong list response
    );

    await HistoryStorage.instance.saveReport(
      userId: userId,
      reportId: newReportId,
      reportData: entry.toJson(),
    );
  }

  /// Helper function para i-proseso ang API response (bago man o galing history)
  void _processApiResponse(List<dynamic> apiResponse) {
    if (apiResponse.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = "Received empty results, cannot generate report.";
        });
      }
      return;
    }

    // BAGO: I-print ang buong response galing sa API para ma-check
    print("--- RAW API RESPONSE ---");
    print(jsonEncode(apiResponse)); // I-print as JSON string
    print("------------------------");

    // Kalkulahin ang stats
    totalSentences = apiResponse.length;
    plagiarizedSentences =
        apiResponse.where((res) => res['label'] != 'Original').length;
    plagiarismPercentage = (totalSentences == 0)
        ? 0.0
        : (plagiarizedSentences / totalSentences) * 100;

    // -----------------------------------------------------------------
    // BINAGO: Kunin ang 'closest_text' bilang source
    // -----------------------------------------------------------------
    final Set<String> uniqueClosestTexts = {};
    final List<Map<String, dynamic>> allSources = [];

    for (var result in apiResponse) {
      final label = result['label'] as String?;
      if (label != 'Original') {
        // ---- ITO ANG BAGONG LOGIC ---
        final originalSentence = result['text'] as String? ?? 'No original text';
        final closestText =
            result['closest_text'] as String? ?? 'No similar text found.';

        // Gamitin ang closest_text bilang "unique" key para iwas duplicate
        if (uniqueClosestTexts.add(closestText)) {
          // Gumawa ng "source" object na ipapakita
          allSources.add({
            "title":
                'Flagged: "$originalSentence"', // Title ay ang original sentence
            "link": "", // Walang link galing sa API
            "snippet":
                'Found similarity with (from local data): "$closestText"' // Snippet ay ang closest_text
          });
        }
        // ---- WAKAS NG BAGONG LOGIC ---
      }
    }
    // -----------------------------------------------------------------

    // Bumuo ng AI Explanation at Text Highlights
    aiExplanation = _generateAIExplanation(apiResponse);
    spans = _highlightText(apiResponse);

    // BAGO: I-print kung ilang sources ang nahanap
    print("Natagpuang unique local sources: ${allSources.length}");

    if (mounted) {
      setState(() {
        _loading = false;
        _googleSources = allSources; // <-- SET STATE (gamit pa rin ang variable name na ito)
      });
    }
  }

  // -----------------------------------------------------------------
  // BINAGO: Ang function na ito ay gumagamit na ngayon ng list response
  // -----------------------------------------------------------------
  List<InlineSpan> _highlightText(List<dynamic> apiResponse) {
    List<InlineSpan> builtSpans = [];

    for (var result in apiResponse) {
      final text = result['text'] as String? ?? '';
      final label = result['label'] as String? ?? 'Original';
      final isPlagiarized = (label == 'Suspicious' || label == 'Plagiarized');

      builtSpans.add(
        TextSpan(
          text: '$text ', // Idagdag ang sentence at isang space
          style: TextStyle(
            color: isPlagiarized ? Colors.red : Colors.black,
            fontWeight: isPlagiarized ? FontWeight.bold : FontWeight.normal,
            backgroundColor:
                isPlagiarized ? Colors.red.withOpacity(0.15) : null,
          ),
        ),
      );
    }
    return builtSpans;
  }

  /// Builds the summary card showing stats
  Widget _buildSummaryCard(int total, int plagiarized, double percentage) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.15),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildSummaryItem("Total Sentences", total.toString(), Icons.article),
          _buildSummaryItem(
              "Flagged", plagiarized.toString(), Icons.warning_amber),
          _buildSummaryItem(
              "Plagiarized", "${percentage.toStringAsFixed(1)}%", Icons.percent),
        ],
      ),
    );
  }

  /// Helper for summary stats
  Widget _buildSummaryItem(String title, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, size: 30, color: const Color(0xFF43C5FC)),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        Text(
          title,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
      ],
    );
  }

  // -----------------------------------------------------------------
  // BINAGO: Ang function na ito ay gumagamit na rin ng list response
  // -----------------------------------------------------------------
  String _generateAIExplanation(List<dynamic> apiResponse) {
    if (widget.isFromHistory) {
      return 'Loaded from history: ${plagiarizedSentences > 0 ? "Suspicious" : "Original"} (${plagiarismPercentage.toStringAsFixed(1)}%)';
    }

    if (plagiarizedSentences == 0) {
      return 'Great! The AI found no significant similarities to known sources. This document appears to be original.';
    }

    // Hanapin ang unang plagiarized sentence
    var firstFlagged = apiResponse.firstWhere(
      (res) => res['label'] != 'Original',
      orElse: () => null,
    );

    if (firstFlagged == null) {
      return 'AI analysis complete. Please review the highlighted text.';
    }

    // Tiyakin na ang 'confidence' ay double
    double confidence = 0.0;
    if (firstFlagged['confidence'] is num) {
      confidence = (firstFlagged['confidence'] as num).toDouble();
    }

    String closestText = firstFlagged['closest_text'] ?? 'a known source';
    if (closestText.length > 70) {
      closestText = '${closestText.substring(0, 70)}...';
    }

    // BINAGO: Mas klaro na explanation
    return 'The AI detected a ${plagiarismPercentage.toStringAsFixed(1)}% similarity. At least $plagiarizedSentences sentence(s) matched text from the local database, starting with a text similar to: "$closestText" (Confidence: ${confidence.toStringAsFixed(1)}%)';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Generating Report...'),
          backgroundColor: const Color(0xFF43C5FC),
          iconTheme: const IconThemeData(color: Colors.white),
          titleTextStyle: const TextStyle(
              color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFFF5F9FC),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 20),
              Text('Analyzing text, please wait...',
                  style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      );
    }

    if (_errorMessage.isNotEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Error'),
          backgroundColor: const Color(0xFF43C5FC),
          iconTheme: const IconThemeData(color: Colors.white),
          titleTextStyle: const TextStyle(
              color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFFF5F9FC),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 60),
                const SizedBox(height: 20),
                const Text('Failed to Generate Report',
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Text(_errorMessage, textAlign: TextAlign.center),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Go Back'),
                )
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF43C5FC),
        centerTitle: true,
        elevation: 3,
        shadowColor: Colors.black.withOpacity(0.2),
        title: Text(
          'Plagiarism Report',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      backgroundColor: const Color(0xFFF5F9FC),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummaryCard(
                  totalSentences, plagiarizedSentences, plagiarismPercentage),
              const Text(
                'AI Explanation:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue.shade100)),
                child: Text(
                  aiExplanation,
                  style: const TextStyle(
                      fontSize: 14, color: Colors.black87, height: 1.4),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Detected Text with Highlights:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200)),
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 16, height: 1.5, color: Colors.black),
                    children: spans,
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // -----------------------------------------------------------------
              // BAGO: Listahan ng Possible Sources
              // -----------------------------------------------------------------
              const Text(
                'Possible Sources (from Local Database):', // <-- BINAGO ANG TITLE
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (_googleSources.isEmpty && plagiarizedSentences > 0)
                Container(
                  padding: const EdgeInsets.all(12),
                  width: double.infinity,
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200)),
                  child: const Text(
                    'AI detected matches, but no external Google sources were returned.', // Ito ay mananatili
                    style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                    textAlign: TextAlign.center,
                  ),
                )
              else if (_googleSources.isEmpty && plagiarizedSentences == 0)
                Container(
                  padding: const EdgeInsets.all(12),
                  width: double.infinity,
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200)),
                  child: const Text(
                    'No sources found.',
                    style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _googleSources.length,
                  itemBuilder: (context, index) {
                    final source = _googleSources[index];
                    return SourceCard(
                      title: source['title'] as String? ?? 'No Title',
                      url: source['link'] as String? ?? '', // Ito ay magiging empty string
                      snippet: source['snippet'] as String? ??
                          'No snippet available.',
                      onTap: () {
                        final url = source['link'] as String?;
                        if (url != null && url.isNotEmpty) { // Hindi ito mangyayari pero safe na iwan
                          _launchURL(url);
                        }
                      },
                    );
                  },
                ),
              // -----------------------------------------------------------------

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// BAGO: Widget para sa bawat Source Card
// -----------------------------------------------------------------
class SourceCard extends StatelessWidget {
  final String title;
  final String url;
  final String snippet;
  final VoidCallback onTap;

  const SourceCard({
    Key? key,
    required this.title,
    required this.url,
    required this.snippet,
    required this.onTap,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: url.isNotEmpty ? onTap : null, // BINAGO: I-disable ang tap kung walang URL
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF43C5FC), // Match app theme
                    ),
              ),
              const SizedBox(height: 4),
              if (url.isNotEmpty) // BINAGO: Huwag ipakita kung empty ang URL
                Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[600],
                      ),
                ),
              if (url.isNotEmpty) const SizedBox(height: 12),
              if (url.isEmpty) const SizedBox(height: 8), // mas maliit na space kung walang url
              Text(
                snippet,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.black87,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

