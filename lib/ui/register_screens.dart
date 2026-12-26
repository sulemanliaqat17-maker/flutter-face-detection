import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Step 1 of registration. Pops with the entered name.
class RegisterNameScreen extends StatefulWidget {
  const RegisterNameScreen({super.key});

  @override
  State<RegisterNameScreen> createState() => _RegisterNameScreenState();
}

class _RegisterNameScreenState extends State<RegisterNameScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_error != null) setState(() => _error = null);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _controller.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.length < 3) {
      setState(() => _error = "Enter at least 3 characters");
      _focus.requestFocus();
      return;
    }
    Navigator.pop(context, name);
  }

  Widget _chip(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.line),
        ),
        child: Text(t,
            style: AppText.small.copyWith(
                fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.ink)),
      );

  @override
  Widget build(BuildContext context) {
    final bool focused = _focus.hasFocus;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.pop(context)),
        centerTitle: true,
        title: Text("Step 1 of 2",
            style: AppText.small.copyWith(fontWeight: FontWeight.w600)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Row(children: [
              Expanded(child: Container(height: 4, decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(999)))),
              const SizedBox(width: 6),
              Expanded(child: Container(height: 4, decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(999)))),
            ]),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const IconTile(Icons.person_add_alt_1_rounded, size: 56, radius: 18),
                    const SizedBox(height: 20),
                    Text("Who are we registering?", style: AppText.h1),
                    const SizedBox(height: 8),
                    Text(
                        "Enter the person's full name exactly as it should appear when they check in.",
                        style: AppText.body),
                    const SizedBox(height: 28),
                    Text("Full name",
                        style: AppText.small.copyWith(
                            fontWeight: FontWeight.w600, color: AppColors.label)),
                    const SizedBox(height: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.button),
                        boxShadow: focused
                            ? [BoxShadow(color: (_error != null ? AppColors.danger : AppColors.brand).withOpacity(0.12), spreadRadius: 4)]
                            : null,
                      ),
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        onTap: () => setState(() {}),
                        style: AppText.title.copyWith(fontWeight: FontWeight.w500),
                        decoration: InputDecoration(
                          hintText: "e.g. Ayesha Khan",
                          hintStyle: AppText.body.copyWith(color: AppColors.muted),
                          prefixIcon: const Icon(Icons.person_outline_rounded, color: AppColors.body),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(vertical: 17),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.button),
                              borderSide: BorderSide(color: _error != null ? AppColors.danger : AppColors.border, width: 1.5)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(AppRadius.button),
                              borderSide: BorderSide(color: _error != null ? AppColors.danger : AppColors.brand, width: 1.5)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(_error ?? "At least 3 characters",
                        style: AppText.small.copyWith(
                            fontSize: 12,
                            color: _error != null ? AppColors.danger : AppColors.muted)),
                    const SizedBox(height: 24),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(AppRadius.button)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("Next, we'll capture 5 poses",
                              style: AppText.small.copyWith(
                                  fontWeight: FontWeight.w700, color: AppColors.label)),
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            _chip("Straight"), _chip("Left"), _chip("Right"), _chip("Up"), _chip("Down"),
                          ]),
                          const SizedBox(height: 10),
                          Text("Good light on the face, glasses on if worn daily.",
                              style: AppText.small.copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: PrimaryButton("Continue to camera",
                  trailingArrow: true,
                  onPressed: _controller.text.trim().isEmpty ? null : _submit),
            ),
          ],
        ),
      ),
    );
  }
}

/// Registration finished: success, or the face already belongs to someone.
/// Pops with a [ResultAction] (retry = "try a check-in now").
class RegisterResultScreen extends StatefulWidget {
  const RegisterResultScreen({super.key, required this.outcome});
  final RegisterOutcome outcome;

  @override
  State<RegisterResultScreen> createState() => _RegisterResultScreenState();
}

class _RegisterResultScreenState extends State<RegisterResultScreen> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
  }

  Widget _line(String k, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          Expanded(child: Text(k, style: AppText.small.copyWith(fontSize: 14))),
          Text(v, style: AppText.title.copyWith(fontSize: 14, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final o = widget.outcome;
    if (o.kind == RegisterResultKind.duplicate) return _duplicate(context, o);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            children: [
              const Spacer(flex: 2),
              SizedBox(
                width: 168,
                height: 168,
                child: Stack(alignment: Alignment.center, children: [
                  Container(decoration: const BoxDecoration(color: AppColors.successTint, shape: BoxShape.circle)),
                  Container(
                      margin: const EdgeInsets.all(18),
                      decoration: const BoxDecoration(color: Color(0xFFD1FADF), shape: BoxShape.circle)),
                  FacePhoto(o.facePng, size: 116),
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4)),
                      child: const Icon(Icons.check_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 32),
              Text("Face registered", style: AppText.h1),
              const SizedBox(height: 10),
              Text("${o.name} can now check in with their face on this device.",
                  textAlign: TextAlign.center, style: AppText.body),
              const SizedBox(height: 28),
              AppCard(
                child: Column(children: [
                  _line("Poses captured", "5 of 5"),
                  const Divider(height: 1, color: AppColors.lineSoft),
                  _line("Duplicate check", "No match found", color: AppColors.successDark),
                ]),
              ),
              const Spacer(flex: 3),
              PrimaryButton("Try a check-in now",
                  onPressed: () => Navigator.pop(context, ResultAction.retry)),
              const SizedBox(height: 10),
              SecondaryButton("Done",
                  onPressed: () => Navigator.pop(context, ResultAction.home)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _duplicate(BuildContext context, RegisterOutcome o) {
    final int pct = ((o.matchScore ?? 0) * 100).round().clamp(0, 100);
    return Scaffold(
      backgroundColor: AppColors.ink.withOpacity(0.55),
      body: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SheetHandle(),
                  const SizedBox(height: 24),
                  const IconTile(Icons.info_outline_rounded,
                      size: 52, radius: 16,
                      color: AppColors.cautionDark, background: AppColors.cautionTint),
                  const SizedBox(height: 16),
                  Text("This face is already registered",
                      textAlign: TextAlign.center, style: AppText.h2.copyWith(fontSize: 24)),
                  const SizedBox(height: 8),
                  Text("It closely matches an existing person, so we didn't create a duplicate.",
                      textAlign: TextAlign.center, style: AppText.body),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(children: [
                        FacePhoto(o.facePng, size: 96, borderColor: AppColors.caution, borderWidth: 3),
                        const SizedBox(height: 8),
                        Text("Just captured", style: AppText.small.copyWith(fontSize: 12, fontWeight: FontWeight.w600)),
                      ]),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 30, 14, 0),
                        child: Column(children: [
                          Text("$pct%", style: AppText.title.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.cautionDark)),
                          Text("match", style: AppText.small.copyWith(fontSize: 11, color: AppColors.muted)),
                        ]),
                      ),
                      Column(children: [
                        FacePhoto(o.matchFacePng, size: 96, borderColor: AppColors.caution, borderWidth: 3),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: 110,
                          child: Text(o.matchName ?? "On file",
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink)),
                        ),
                      ]),
                    ],
                  ),
                  const SizedBox(height: 28),
                  PrimaryButton("Got it", onPressed: () => Navigator.pop(context, ResultAction.home)),
                  const SizedBox(height: 10),
                  SecondaryButton("Register a different person",
                      onPressed: () => Navigator.pop(context, ResultAction.register)),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: DiagnosticsLine(ResultDiagnostics(
                        reason: 'duplicate', idBest: o.matchScore)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
