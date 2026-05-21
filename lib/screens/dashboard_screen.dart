import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../widgets/report_section.dart';

class DashboardScreen extends StatefulWidget {
  final String empcode;
  final double latitude;
  final double longitude;
  final String empname;

  const DashboardScreen({
    super.key,
    required this.empcode,
    required this.latitude,
    required this.longitude,
    required this.empname,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Station / API state
  String? stationName;
  String? division;
  double? distance;
  bool isLoading = true;
  String? errorMsg;

  // Punch state
  String? punchInTime;
  String? punchOutTime;
  bool isPunching = false;
  bool isPunchedIn = false;
  bool isTodayStatusLoading = true;

  // Reports data
  List<Map<String, dynamic>> reportData = [];
  bool isReportLoading = false;
  List<Map<String, dynamic>> teamMembers = [];
  String? selectedEmpcode;

  // ✅ Single callback to trigger dialog rebuild from anywhere
  VoidCallback? _dialogSetState;

  final String baseUrl = "http://medha.co.in:5000/";

  @override
  void initState() {
    super.initState();
    fetchStationInfo();
    fetchTodayPunchStatus();
  }

  // ==========================
  // API CALLS
  // ==========================
  Future<void> fetchStationInfo() async {
    setState(() => isLoading = true);
    final url = Uri.parse("${baseUrl}get_station");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "latitude": widget.latitude,
          "longitude": widget.longitude,
        }),
      );

      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data["status"] == "success") {
        final stationData = data["data"];
        setState(() {
          stationName = stationData["station_name"];
          division = stationData["division"];
          distance = (stationData["distance"] as num).toDouble();
          isLoading = false;
        });
      } else {
        setState(() {
          errorMsg = data["message"];
          isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        errorMsg = "Failed to load station";
        isLoading = false;
      });
    }
  }

  Future<void> fetchTeamMembers() async {
    final url = Uri.parse("${baseUrl}get_team_members");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"empcode": widget.empcode}),
      );

      if (response.statusCode != 200) {
        throw Exception("HTTP ${response.statusCode}");
      }

      final data = jsonDecode(response.body);

      if (data["status"] != "success") {
        throw Exception(data["message"] ?? "API failed");
      }

      final raw = data["data"];
      if (raw is! List) throw Exception("Invalid data format");

      final List<Map<String, dynamic>> fetchedMembers = raw
          .map<Map<String, dynamic>>((item) {
            final map = Map<String, dynamic>.from(item as Map);
            return {
              "value": map["value"]?.toString() ?? "",
              "label": map["label"]?.toString() ?? "",
            };
          })
          .toList();

      final selfCode = widget.empcode.toString();
      fetchedMembers.removeWhere((m) => m["value"].toString() == selfCode);
      fetchedMembers.insert(0, {
        "value": selfCode,
        "label": widget.empname.toString(),
      });

      final selected = fetchedMembers.isNotEmpty
          ? fetchedMembers.first["value"].toString()
          : null;

      setState(() {
        teamMembers = fetchedMembers;
        selectedEmpcode = selected;
        isReportLoading = true;
      });

      _dialogSetState?.call();

      if (selectedEmpcode != null) {
        await fetchReportDataFor(selectedEmpcode!);
      }
    } catch (e) {
      if (mounted) showMessage("Error: $e");
    }
  }

  Future<void> fetchReportDataFor(String empcode) async {
    setState(() => isReportLoading = true);
    _dialogSetState?.call();

    final url = Uri.parse("${baseUrl}user_punch_master");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"empcode": empcode}),
      );

      final data = jsonDecode(response.body);
      if (data["status"] == "success") {
        setState(() {
          reportData = List<Map<String, dynamic>>.from(data["data"]);
        });
      }
    } catch (e) {
      if (mounted) showMessage("Failed to load reports");
    }

    setState(() => isReportLoading = false);
    _dialogSetState?.call();
  }

  Future<void> fetchTodayPunchStatus() async {
    setState(() => isTodayStatusLoading = true);
    final url = Uri.parse("${baseUrl}get_today_punch");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"empcode": widget.empcode}),
      );

      final data = jsonDecode(response.body);
      if (data["status"] == "success") {
        final pi = data["punch_in"];
        final po = data["punch_out"];

        setState(() {
          punchInTime = pi;
          punchOutTime = po;
          if (pi == null) {
            isPunchedIn = false;
          } else if (po == null || po == "00:00" || po == "-") {
            isPunchedIn = true;
          } else {
            isPunchedIn = false;
          }
        });
      }
    } catch (e) {
      // ignore
    }
    setState(() => isTodayStatusLoading = false);
  }

  // ==========================
  // PUNCH ACTIONS
  // ✅ _dialogSetState?.call() after every state change so dialog rebuilds
  // ==========================
  Future<void> punchInApi() async {
    if (isPunching) return;
    setState(() => isPunching = true);
    _dialogSetState?.call(); // show loading spinner in dialog

    final url = Uri.parse("${baseUrl}punch_in");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "empcode": widget.empcode,
          "latitude": widget.latitude,
          "longitude": widget.longitude,
          "station": stationName,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data["status"] == "success") {
        setState(() {
          punchInTime = data["in_time"];
          isPunchedIn = true; // ✅ triggers button swap
          isPunching = false;
        });
        // ✅ Rebuild dialog so button switches immediately
        _dialogSetState?.call();
        showMessage("Punch In successful!");
      } else {
        setState(() => isPunching = false);
        _dialogSetState?.call();
        showMessage(data["message"] ?? "Punch In failed");
      }
    } catch (e) {
      setState(() => isPunching = false);
      _dialogSetState?.call();
      showMessage("Punch In Failed");
    }
  }

  Future<void> punchOutApi() async {
    if (isPunching) return;
    setState(() => isPunching = true);
    _dialogSetState?.call(); // show loading spinner in dialog

    final url = Uri.parse("${baseUrl}punch_out");

    try {
      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "empcode": widget.empcode,
          "latitude": widget.latitude,
          "longitude": widget.longitude,
          "station": stationName,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200 && data["status"] == "success") {
        setState(() {
          punchOutTime = data["out_time"];
          isPunchedIn = false; // ✅ both done — button hides
          isPunching = false;
        });
        // ✅ Rebuild dialog so button hides / times update
        _dialogSetState?.call();
        showMessage("Punch Out successful!");
      } else {
        setState(() => isPunching = false);
        _dialogSetState?.call();
        showMessage(data["message"] ?? "Punch Out failed");
      }
    } catch (e) {
      setState(() => isPunching = false);
      _dialogSetState?.call();
      showMessage("Punch Out Failed");
    }
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ==========================
  // OPEN FULL SCREEN PAGE
  // ==========================
  void openPage(
    Widget Function(StateSetter dialogSetState) contentBuilder,
    String title,
  ) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: title,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, anim1, anim2) {
        return SafeArea(
          child: StatefulBuilder(
            builder: (context, dialogSetState) {
              // ✅ Always update callback with latest dialogSetState
              _dialogSetState = () {
                if (mounted) dialogSetState(() {});
              };

              return Scaffold(
                backgroundColor: Colors.white,
                body: Column(
                  children: [
                    // Mini header
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1565C0),
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              _dialogSetState = null;
                              Navigator.of(context).pop();
                            },
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.grey.shade100,
                                border: Border.all(color: Colors.grey.shade300),
                              ),
                              child: const Icon(
                                Icons.close,
                                size: 18,
                                color: Colors.black54,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Page content
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: contentBuilder(dialogSetState),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
      transitionBuilder: (context, anim1, anim2, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOut)),
          child: child,
        );
      },
    ).then((_) {
      _dialogSetState = null;
    });
  }

  // ==========================
  // OVERLAY DETAIL CARDS
  // ==========================
  Widget stationDetailOverlay() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.blue.shade100),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.train, color: Colors.blue.shade700, size: 20),
              const SizedBox(width: 8),
              const Text(
                "Station Details",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: Color(0xFF1565C0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _stationRow("Station", stationName ?? "-"),
          const Divider(),
          _stationRow("Division", division ?? "-"),
          const Divider(),
          _stationRow("Distance (km)", distance?.toStringAsFixed(2) ?? "-"),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  Widget employeeDetailOverlay() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.blue.shade100),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person, color: Colors.blue.shade700, size: 20),
              const SizedBox(width: 8),
              const Text(
                "Employee Details",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: Color(0xFF1565C0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _employeeRow("Employee Code", widget.empcode),
          const Divider(),
          _employeeRow("Employee Name", widget.empname),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  // ==========================
  // HEADER
  // ==========================
  PreferredSizeWidget _appHeader() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(60),
      child: Container(
        color: Colors.white,
        child: SafeArea(
          bottom: false,
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  children: [
                    SvgPicture.asset(
                      'assets/images/medha_logo.svg',
                      height: 28,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      "Medha Online Services",
                      style: TextStyle(
                        fontSize: 14,
                        fontFamily: 'Arial',
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFE72229),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================
  // UI COMPONENTS
  // ==========================
  Widget quickActions() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        _actionButton(
          Icons.access_time,
          "Time",
          Colors.green.shade400,
          () async {
            await fetchTodayPunchStatus();
            openPage((_) => attendanceContent(), "Time");
          },
        ),
        const SizedBox(width: 16),
        _actionButton(Icons.bar_chart, "Time card", Colors.blue.shade400, () {
          setState(() {
            teamMembers = [];
            reportData = [];
            selectedEmpcode = null;
            isReportLoading = true;
          });
          openPage((_) => reportsBlock(), "Time card");
          fetchTeamMembers();
        }),
      ],
    );
  }

  Widget _actionButton(
    IconData icon,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return MouseRegion(
      cursor: SystemMouseCursors.click, // 👈 hand cursor
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 30),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 64,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget stationCard() {
    final card = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.blue.shade100),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.shade50,
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.train, color: Colors.blue.shade700, size: 18),
              const SizedBox(width: 8),
              const Text(
                "Station Info",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 10,
                  color: Color(0xFF1565C0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          isLoading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    _stationRow("Station", stationName ?? "-"),
                    const Divider(),
                    _stationRow("Division", division ?? "-"),
                    const Divider(),
                    _stationRow(
                      "Distance (km)",
                      distance?.toStringAsFixed(2) ?? "-",
                    ),
                  ],
                ),
        ],
      ),
    );

    return InkWell(
      onTap: () => openPage((_) => stationDetailOverlay(), "Station Details"),
      child: card,
    );
  }

  Widget _stationRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 10),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 10, color: Colors.black87),
          ),
        ],
      ),
    );
  }

  // ==========================
  // ATTENDANCE CONTENT
  // ✅ Reads isPunchedIn / punchInTime / punchOutTime from state
  //    _dialogSetState ensures this rebuilds after punch actions
  // ==========================
  Widget attendanceContent() {
    final bool bothDone =
        punchInTime != null &&
        punchOutTime != null &&
        punchOutTime != "00:00" &&
        punchOutTime != "-";

    return isTodayStatusLoading
        ? const Padding(
            padding: EdgeInsets.all(30),
            child: Center(child: CircularProgressIndicator()),
          )
        : Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.blue.shade100),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.shade50,
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                // Date banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 14,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.blue.shade100),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.calendar_today,
                        size: 14,
                        color: Colors.blue.shade600,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        DateFormat('dd MMM yyyy – EEEE').format(DateTime.now()),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.blue.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ✅ Status badge — updates instantly after punch
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: bothDone
                            ? Colors.green.shade500
                            : isPunchedIn
                            ? Colors.blue.shade500
                            : Colors.orange.shade400,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      bothDone
                          ? "Attendance completed for today"
                          : isPunchedIn
                          ? "You are currently punched in"
                          : "Not punched in yet",
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: bothDone
                            ? Colors.green.shade600
                            : isPunchedIn
                            ? Colors.blue.shade600
                            : Colors.orange.shade700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ✅ Punch times row — appears after punch in, updates after punch out
                if (punchInTime != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 16,
                    ),
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade50),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        // Punch In time
                        Column(
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.login,
                                  size: 14,
                                  color: Colors.green.shade600,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "Punch In",
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Colors.green.shade600,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              punchInTime ?? "--:--",
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 1,
                          height: 45,
                          color: Colors.blue.shade100,
                        ),
                        // Punch Out time
                        Column(
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.logout,
                                  size: 14,
                                  color: Colors.red.shade400,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "Punch Out",
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: Colors.red.shade400,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (punchOutTime == null ||
                                      punchOutTime == "00:00" ||
                                      punchOutTime == "-")
                                  ? "--:--"
                                  : punchOutTime!,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color:
                                    (punchOutTime == null ||
                                        punchOutTime == "00:00" ||
                                        punchOutTime == "-")
                                    ? Colors.grey.shade400
                                    : Colors.red.shade600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                // ✅ Button logic:
                //   bothDone        → hide button (attendance complete)
                //   isPunchedIn     → show red "Punch Out" button
                //   !isPunchedIn    → show green "Punch In" button
                if (!bothDone)
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: isPunching
                          ? null
                          : (isPunchedIn ? punchOutApi : punchInApi),
                      icon: isPunching
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              isPunchedIn ? Icons.logout : Icons.login,
                              size: 20,
                            ),
                      label: Text(
                        isPunching
                            ? "Please wait..."
                            : (isPunchedIn ? "Punch Out" : "Punch In"),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isPunchedIn
                            ? Colors.red.shade500
                            : Colors.green.shade600,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),

                // ✅ Completion message when both done
                if (bothDone) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.check_circle,
                          color: Colors.green.shade600,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "Attendance marked for today",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.green.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
  }

  Widget employeeCard() {
    final card = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.blue.shade100),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.shade50,
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person, color: Colors.blue.shade700, size: 18),
              const SizedBox(width: 8),
              const Text(
                "Employee Info",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 10,
                  color: Color(0xFF1565C0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _employeeRow("Employee Code", widget.empcode),
          const Divider(),
          _employeeRow("Employee Name", widget.empname),
        ],
      ),
    );

    return InkWell(
      onTap: () => openPage((_) => employeeDetailOverlay(), "Employee Details"),
      child: card,
    );
  }

  Widget _employeeRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 10),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 10, color: Colors.black87),
          ),
        ],
      ),
    );
  }

  Widget reportsBlock() {
    return ReportSection(
      isReportLoading: isReportLoading,
      reportData: reportData,
      teamMembers: teamMembers,
      selectedEmpcode: selectedEmpcode,
      onEmployeeSelected: (value) {
        setState(() => selectedEmpcode = value);
        fetchReportDataFor(value);
      },
    );
  }

  Widget locationContent() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.blue.shade100),
            boxShadow: [
              BoxShadow(
                color: Colors.blue.shade50,
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_on,
                    color: Colors.blue.shade700,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    "Location Info",
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 10,
                      color: Color(0xFF1565C0),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _stationRow("Latitude", widget.latitude.toString()),
              const Divider(),
              _stationRow("Longitude", widget.longitude.toString()),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget profileContent() {
    return Column(children: [employeeCard(), const SizedBox(height: 12)]);
  }

  // ==========================
  // BUILD
  // ==========================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: _appHeader(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              quickActions(),
              const SizedBox(height: 20),
              stationCard(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF1565C0),
          boxShadow: [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 8,
              offset: Offset(0, -2),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () {},
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.home_outlined, color: Colors.white, size: 22),
                      SizedBox(height: 4),
                      Text(
                        "Home",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => openPage((_) => locationContent(), "Location"),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.location_on_outlined,
                          color: Colors.white70,
                          size: 22,
                        ),
                        SizedBox(height: 4),
                        Text(
                          "Location",
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => openPage((_) => profileContent(), "Profile"),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_outlined,
                          color: Colors.white70,
                          size: 22,
                        ),
                        SizedBox(height: 4),
                        Text(
                          "You",
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
