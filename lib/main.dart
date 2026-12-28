import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final reglages = Reglages();
  await reglages.charger();
  runApp(EdenApp(reglages: reglages));
}

// ---------- REGLAGES ----------
class Reglages extends ChangeNotifier {
  bool sombre = true;
  int couleurIndex = 0;
  double tailleTexte = 16;
  double vitesseVoix = 0.5;
  double hauteurVoix = 1.0;
  String modele = 'qwen2.5:0.5b';
  String adresse = 'http://127.0.0.1:11434';
  String consigne =
      'Tu es Eden, un assistant vocal. Réponds toujours en français, en phrases courtes et claires.';
  bool lireReponses = true;

  static const List<Color> couleurs = [
    Colors.deepPurple,
    Colors.green,
    Colors.blue,
    Colors.orange,
    Colors.pink,
    Colors.teal,
  ];
  static const List<String> nomsCouleurs = [
    'Violet',
    'Vert',
    'Bleu',
    'Orange',
    'Rose',
    'Turquoise',
  ];

  Color get couleur => couleurs[couleurIndex];

  Future<void> charger() async {
    final p = await SharedPreferences.getInstance();
    sombre = p.getBool('sombre') ?? true;
    couleurIndex = p.getInt('couleurIndex') ?? 0;
    tailleTexte = p.getDouble('tailleTexte') ?? 16;
    vitesseVoix = p.getDouble('vitesseVoix') ?? 0.5;
    hauteurVoix = p.getDouble('hauteurVoix') ?? 1.0;
    modele = p.getString('modele') ?? modele;
    adresse = p.getString('adresse') ?? adresse;
    consigne = p.getString('consigne') ?? consigne;
    lireReponses = p.getBool('lireReponses') ?? true;
  }

  Future<void> sauver() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('sombre', sombre);
    await p.setInt('couleurIndex', couleurIndex);
    await p.setDouble('tailleTexte', tailleTexte);
    await p.setDouble('vitesseVoix', vitesseVoix);
    await p.setDouble('hauteurVoix', hauteurVoix);
    await p.setString('modele', modele);
    await p.setString('adresse', adresse);
    await p.setString('consigne', consigne);
    await p.setBool('lireReponses', lireReponses);
    notifyListeners();
  }
}

// ---------- APPLICATION ----------
class EdenApp extends StatelessWidget {
  final Reglages reglages;
  const EdenApp({super.key, required this.reglages});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: reglages,
      builder: (context, _) {
        return MaterialApp(
          title: 'Eden',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: reglages.couleur,
            brightness: reglages.sombre ? Brightness.dark : Brightness.light,
          ),
          home: EdenPage(reglages: reglages),
        );
      },
    );
  }
}

class Message {
  final String texte;
  final bool deMoi;
  Message(this.texte, this.deMoi);
}

// ---------- PAGE PRINCIPALE ----------
class EdenPage extends StatefulWidget {
  final Reglages reglages;
  const EdenPage({super.key, required this.reglages});
  @override
  State<EdenPage> createState() => _EdenPageState();
}

class _EdenPageState extends State<EdenPage> {
  final stt.SpeechToText _micro = stt.SpeechToText();
  final FlutterTts _voix = FlutterTts();
  final ScrollController _defilement = ScrollController();
  final List<Message> _messages = [];
  final List<Map<String, String>> _historique = [];

  bool _modeConversation = false;
  bool _ecoute = false;
  bool _reflechit = false;
  bool _ollamaOk = false;
  String _statut = 'Appuie pour parler';

  Reglages get r => widget.reglages;

  @override
  void initState() {
    super.initState();
    _initialiser();
  }

  Future<void> _initialiser() async {
    await Permission.microphone.request();
    await _micro.initialize();
    await _voix.setLanguage('fr-FR');
    _voix.setCompletionHandler(() {
      if (_modeConversation) _ecouter();
    });
    _verifierOllama();
  }

  Future<void> _verifierOllama() async {
    try {
      final rep = await http
          .get(Uri.parse('${r.adresse}/api/tags'))
          .timeout(const Duration(seconds: 3));
      setState(() => _ollamaOk = rep.statusCode == 200);
    } catch (_) {
      setState(() => _ollamaOk = false);
    }
  }

  Future<void> _basculer() async {
    if (_modeConversation) {
      _modeConversation = false;
      await _micro.stop();
      await _voix.stop();
      setState(() {
        _ecoute = false;
        _statut = 'Conversation arrêtée';
      });
    } else {
      await _verifierOllama();
      _modeConversation = true;
      _ecouter();
    }
  }

  Future<void> _ecouter() async {
    if (!_modeConversation) return;
    setState(() {
      _ecoute = true;
      _statut = 'Je t\'écoute...';
    });
    await _micro.listen(
      localeId: 'fr_FR',
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      onResult: (res) {
        if (res.finalResult) {
          setState(() => _ecoute = false);
          if (res.recognizedWords.trim().isEmpty) {
            _ecouter();
          } else {
            _envoyer(res.recognizedWords);
          }
        }
      },
    );
  }

  void _descendre() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_defilement.hasClients) {
        _defilement.animateTo(
          _defilement.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _envoyer(String texte) async {
    setState(() {
      _messages.add(Message(texte, true));
      _reflechit = true;
      _statut = 'Eden réfléchit...';
    });
    _descendre();
    _historique.add({'role': 'user', 'content': texte});
    try {
      final reponse = await http
          .post(
            Uri.parse('${r.adresse}/api/chat'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': r.modele,
              'messages': [
                {'role': 'system', 'content': r.consigne},
                ..._historique,
              ],
              'stream': false,
            }),
          )
          .timeout(const Duration(minutes: 2));
      final data = jsonDecode(utf8.decode(reponse.bodyBytes));
      final texteReponse = (data['message']['content'] as String).trim();
      _historique.add({'role': 'assistant', 'content': texteReponse});
      setState(() {
        _messages.add(Message(texteReponse, false));
        _reflechit = false;
        _ollamaOk = true;
        _statut = r.lireReponses ? 'Eden parle...' : 'Appuie pour parler';
      });
      _descendre();
      if (r.lireReponses) {
        await _voix.setSpeechRate(r.vitesseVoix);
        await _voix.setPitch(r.hauteurVoix);
        await _voix.speak(texteReponse);
      } else if (_modeConversation) {
        _ecouter();
      }
    } catch (e) {
      setState(() {
        _reflechit = false;
        _ollamaOk = false;
        _statut = 'Erreur : Ollama tourne-t-il dans Termux ?';
        _modeConversation = false;
      });
    }
  }

  void _effacer() {
    setState(() {
      _messages.clear();
      _historique.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurBouton = _modeConversation
        ? (_reflechit ? Colors.orange : Colors.red)
        : Colors.green;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Eden'),
            const SizedBox(width: 10),
            Icon(Icons.circle,
                size: 12, color: _ollamaOk ? Colors.green : Colors.red),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Effacer la conversation',
            onPressed: _effacer,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Réglages',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => PageReglages(reglages: r)),
              );
              _verifierOllama();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Text(
                      'Dis bonjour à Eden',
                      style: TextStyle(
                          fontSize: r.tailleTexte + 2,
                          color: theme.colorScheme.outline),
                    ),
                  )
                : ListView.builder(
                    controller: _defilement,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, i) {
                      final m = _messages[i];
                      return Align(
                        alignment: m.deMoi
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 5),
                          padding: const EdgeInsets.all(12),
                          constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.8),
                          decoration: BoxDecoration(
                            color: m.deMoi
                                ? theme.colorScheme.secondaryContainer
                                : theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(m.texte,
                              style: TextStyle(fontSize: r.tailleTexte)),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_statut, style: TextStyle(fontSize: r.tailleTexte)),
          ),
          GestureDetector(
            onTap: _basculer,
            child: CircleAvatar(
              radius: 44,
              backgroundColor: couleurBouton,
              child: Icon(_modeConversation ? Icons.stop : Icons.mic,
                  size: 44, color: Colors.white),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }
}

// ---------- PAGE DES REGLAGES ----------
class PageReglages extends StatefulWidget {
  final Reglages reglages;
  const PageReglages({super.key, required this.reglages});
  @override
  State<PageReglages> createState() => _PageReglagesState();
}

class _PageReglagesState extends State<PageReglages> {
  Reglages get r => widget.reglages;
  late final TextEditingController _modeleCtrl;
  late final TextEditingController _adresseCtrl;
  late final TextEditingController _consigneCtrl;

  @override
  void initState() {
    super.initState();
    _modeleCtrl = TextEditingController(text: r.modele);
    _adresseCtrl = TextEditingController(text: r.adresse);
    _consigneCtrl = TextEditingController(text: r.consigne);
  }

  @override
  void dispose() {
    _modeleCtrl.dispose();
    _adresseCtrl.dispose();
    _consigneCtrl.dispose();
    super.dispose();
  }

  Widget _titre(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t,
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        children: [
          _titre('APPARENCE'),
          SwitchListTile(
            title: const Text('Thème sombre'),
            value: r.sombre,
            onChanged: (v) {
              r.sombre = v;
              r.sauver();
              setState(() {});
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: List.generate(Reglages.couleurs.length, (i) {
                return GestureDetector(
                  onTap: () {
                    r.couleurIndex = i;
                    r.sauver();
                    setState(() {});
                  },
                  child: Tooltip(
                    message: Reglages.nomsCouleurs[i],
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: Reglages.couleurs[i],
                      child: r.couleurIndex == i
                          ? const Icon(Icons.check, color: Colors.white)
                          : null,
                    ),
                  ),
                );
              }),
            ),
          ),
          ListTile(
            title: Text('Taille du texte : ${r.tailleTexte.round()}'),
            subtitle: Slider(
              min: 12,
              max: 28,
              divisions: 16,
              value: r.tailleTexte,
              onChanged: (v) {
                r.tailleTexte = v;
                r.sauver();
                setState(() {});
              },
            ),
          ),
          _titre('VOIX D\'EDEN'),
          SwitchListTile(
            title: const Text('Lire les réponses à voix haute'),
            value: r.lireReponses,
            onChanged: (v) {
              r.lireReponses = v;
              r.sauver();
              setState(() {});
            },
          ),
          ListTile(
            title: Text('Vitesse : ${r.vitesseVoix.toStringAsFixed(2)}'),
            subtitle: Slider(
              min: 0.2,
              max: 1.0,
              value: r.vitesseVoix,
              onChanged: (v) {
                r.vitesseVoix = v;
                r.sauver();
                setState(() {});
              },
            ),
          ),
          ListTile(
            title: Text('Hauteur : ${r.hauteurVoix.toStringAsFixed(2)}'),
            subtitle: Slider(
              min: 0.5,
              max: 2.0,
              value: r.hauteurVoix,
              onChanged: (v) {
                r.hauteurVoix = v;
                r.sauver();
                setState(() {});
              },
            ),
          ),
          _titre('OLLAMA'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TextField(
              controller: _modeleCtrl,
              decoration: const InputDecoration(
                  labelText: 'Modèle', border: OutlineInputBorder()),
              onChanged: (v) {
                r.modele = v.trim();
                r.sauver();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TextField(
              controller: _adresseCtrl,
              decoration: const InputDecoration(
                  labelText: 'Adresse du serveur',
                  border: OutlineInputBorder()),
              onChanged: (v) {
                r.adresse = v.trim();
                r.sauver();
              },
            ),
          ),
          _titre('PERSONNALITÉ D\'EDEN'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: TextField(
              controller: _consigneCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                  labelText: 'Consigne de départ',
                  border: OutlineInputBorder()),
              onChanged: (v) {
                r.consigne = v;
                r.sauver();
              },
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
