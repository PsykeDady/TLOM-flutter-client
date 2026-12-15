import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../state/session_controller.dart';
import 'theme.dart';
import 'widgets.dart';

const shellGradient = LinearGradient(
  begin: Alignment(-0.6, -1),
  end: Alignment(0.6, 1),
  colors: [Color(0xFF24253A), TlomColors.background, Color(0xFF151622)],
  stops: [0, 0.45, 1],
);

/// Sign-in screen. It adds the server settings, because —
/// unlike the web client — it is not served by the backend it talks to.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final session = context.watch<SessionController>();
    final error = switch (session.loginError) {
      LoginError.failed => t('login.failed'),
      LoginError.portBusy => t('login.portBusy'),
      null => null,
    };
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: shellGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.s5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 384),
                child: GameCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Eyebrow(t('app.name')),
                      Semantics(
                        header: true,
                        child: Text(
                          t('login.title'),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.s3),
                      Text(t('login.hint'), style: TlomText.muted),
                      const SizedBox(height: Space.s4),
                      if (error != null)
                        Notice(warning: true, child: Text(error)),
                      if (session.loggingIn && session.canCancelLogin) ...[
                        Notice(child: Text(t('login.waiting'))),
                        GameButton.secondary(
                          label: t('login.cancel'),
                          onPressed: session.cancelLogin,
                        ),
                      ] else
                        GameButton(
                          label: t('login.signIn'),
                          onPressed: session.loggingIn ? null : session.login,
                        ),
                      const SizedBox(height: Space.s3),
                      Align(
                        child: TextButton.icon(
                          onPressed: session.loggingIn
                              ? null
                              : () => showGameModal<void>(
                                  context,
                                  builder: (_) => const ServerSettingsForm(),
                                ),
                          icon: const Icon(Icons.dns_outlined, size: 18),
                          label: Text(t('server.open')),
                          style: TextButton.styleFrom(
                            foregroundColor: TlomColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the TLOM server and its OIDC issuer live. Saved on the device; build defaults via `--dart-define`.
class ServerSettingsForm extends StatefulWidget {
  const ServerSettingsForm({super.key});

  @override
  State<ServerSettingsForm> createState() => _ServerSettingsFormState();
}

class _ServerSettingsFormState extends State<ServerSettingsForm> {
  late final TextEditingController _apiUrl;
  late final TextEditingController _authority;
  late final TextEditingController _clientId;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    final config = context.read<SessionController>().config;
    _apiUrl = TextEditingController(text: config.apiUrl);
    _authority = TextEditingController(text: config.oidcAuthority);
    _clientId = TextEditingController(text: config.oidcClientId);
  }

  @override
  void dispose() {
    _apiUrl.dispose();
    _authority.dispose();
    _clientId.dispose();
    super.dispose();
  }

  void _fill(ServerConfig config) => setState(() {
    _apiUrl.text = config.apiUrl;
    _authority.text = config.oidcAuthority;
    _clientId.text = config.oidcClientId;
    _invalid = false;
  });

  Future<void> _save() async {
    final config = ServerConfig(
      apiUrl: _apiUrl.text,
      oidcAuthority: _authority.text,
      oidcClientId: _clientId.text,
    ).normalized();
    if (!config.valid) {
      setState(() => _invalid = true);
      return;
    }
    final session = context.read<SessionController>();
    final navigator = Navigator.of(context);
    await session.updateConfig(config);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s3,
      children: [
        ModalHeader(t('server.title')),
        Text(t('server.hint'), style: TlomText.muted),
        LabeledField(
          label: t('server.apiUrl'),
          child: GameTextField(
            controller: _apiUrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            hint: 'https://…/api/v1',
          ),
        ),
        LabeledField(
          label: t('server.authority'),
          child: GameTextField(
            controller: _authority,
            keyboardType: TextInputType.url,
            autocorrect: false,
            hint: 'https://…/realms/tlom',
          ),
        ),
        LabeledField(
          label: t('server.clientId'),
          child: GameTextField(controller: _clientId, autocorrect: false),
        ),
        if (_invalid)
          Text(
            t('server.invalid'),
            style: const TextStyle(
              color: TlomColors.warning,
              fontWeight: FontWeight.w700,
            ),
          ),
        Row(
          spacing: Space.s2,
          children: [
            Expanded(
              child: GameButton.secondary(
                label: t('server.reset'),
                onPressed: () => _fill(ServerConfig.defaults()),
              ),
            ),
            Expanded(
              child: GameButton(label: t('server.save'), onPressed: _save),
            ),
          ],
        ),
      ],
    );
  }
}
