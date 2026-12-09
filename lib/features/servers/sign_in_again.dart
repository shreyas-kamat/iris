/// The "Sign in" button for a server whose browser sign-in has ended.
///
/// Shared by the link-status screen and the server switcher so both run the
/// same flow and say the same thing when it does not finish.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/failure.dart';
import '../../data/net/server_config.dart';
import '../../design/components/controls.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';

class SignInAgainButton extends ConsumerStatefulWidget {
  const SignInAgainButton({
    required this.server,
    this.expand = false,
    this.showFailure = true,
    this.tone = IrisButtonTone.primary,
    super.key,
  });

  final ServerConfig server;
  final bool expand;

  /// Whether a failed attempt is written under the button. A cramped row can
  /// leave it out; the link-status screen always shows it.
  final bool showFailure;

  final IrisButtonTone tone;

  @override
  ConsumerState<SignInAgainButton> createState() => _SignInAgainButtonState();
}

class _SignInAgainButtonState extends ConsumerState<SignInAgainButton> {
  bool _busy = false;
  IrisFailure? _failure;

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _failure = null;
    });
    final result = await ref
        .read(serverRepositoryProvider)
        .reauthorize(widget.server, browser: ref.read(browserSignInProvider));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failure = result.failureOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final button = IrisButton(
      label: 'Sign in',
      tone: widget.tone,
      expand: widget.expand,
      busy: _busy,
      onPressed: () => unawaited(_signIn()),
    );
    final message = _failure?.message;
    if (!widget.showFailure || message == null) return button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        button,
        const SizedBox(height: IrisSpace.sm),
        Text(
          message,
          style: context.type.caption.copyWith(color: context.palette.inkMuted),
        ),
      ],
    );
  }
}
