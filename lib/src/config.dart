import 'dart:io';

const _defaultConfig = {
  'databasePath': './dmarks.db',
  'userAgent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:134.0) Gecko/20100101 Firefox/134.0',
  'defaultHeaders': {
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.8,ko;q=0.5,es-AR;q=0.3',
    'Connection': 'keep-alive',
    'Upgrade-Insecure-Requests': '1',
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'none',
    'Sec-Fetch-User': '?1',
  },
  'requestTimeout': 30,
  'maxRedirects': 5,
  'maxRetries': 3,
  'batchSize': 10,
  'batchLimit': 10,
};

/// Configuration setup
class Config {
  static final Config _instance = Config._internal();

  /// Constructor to return the singleton instance
  factory Config() {
    return _instance;
  }

  // Private constructor
  Config._internal() {
    loadFromFile('dmarks.yaml');
  }

  /// Path where the database is stored
  late String databasePath;

  /// User agent to use for requests
  late String userAgent;

  /// Default headers to use for requests
  late Map<String, String> defaultHeaders;

  /// How much time to wait for a request to complete
  late Duration requestTimeout;

  /// Maximum number of redirects to follow
  late int maxRedirects;

  /// Maximum number of retries when get an error doing a request
  late int maxRetries;

  /// Batch size for fetching bookmarks
  late int batchSize;

  /// Batch limit for fetching bookmarks
  late int batchLimit;

  /// Load configuration from a file
  Future<void> loadFromFile(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      _setDefaults();
      return;
    }
    throw Exception('Implements read config file: $filePath');
  }

  void _setDefaults() {
    databasePath = _defaultConfig['databasePath']! as String;
    userAgent = _defaultConfig['userAgent']! as String;
    defaultHeaders = Map<String, String>.from(_defaultConfig['defaultHeaders']! as Map<String, String>);
    requestTimeout = Duration(seconds: _defaultConfig['requestTimeout']! as int);
    maxRedirects = _defaultConfig['maxRedirects']! as int;
    maxRetries = _defaultConfig['maxRetries']! as int;
    batchSize = _defaultConfig['batchSize']! as int;
    batchLimit = _defaultConfig['batchLimit']! as int;
  }
}
