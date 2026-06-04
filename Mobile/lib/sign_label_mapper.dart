class SignLabelMapper {
  static const Map<String, String> tagalogLabels = {
    'ALWAYS': 'Palagi',
    'BEAUTIFUL': 'Maganda',
    'BLUE': 'Asul',
    'BROTHER': 'Kapatid na Lalaki',
    'DRINK': 'Uminom',
    'EAT': 'Kumain',
    'FAMILY': 'Pamilya',
    'FINE': 'Mabuti',
    'FRIEND': 'Kaibigan',
    'GOODAFTERNOON': 'Magandang Hapon',
    'GOODBYE': 'Paalam',
    'GOODMORNING': 'Magandang Umaga',
    'GRANDFATHER': 'Lolo',
    'GRANDMOTHER': 'Lola',
    'GREEN': 'Berde',
    'HANDSOME': 'Gwapo',
    'HAPPY': 'Masaya',
    'HELLO': 'Kumusta',
    'HELP': 'Tulong',
    'HOUSE': 'Bahay',
    'HUNGRY': 'Gutom',
    'HURRY': 'Bilisan',
    'LOVE': 'Mahal',
    'NO': 'Hindi',
    'PLEASE': 'Pakiusap',
    'SAD': 'Malungkot',
    'SCHOOL': 'Paaralan',
    'SISTER': 'Kapatid na Babae',
    'SORRY': 'Paumanhin',
    'THANKYOU': 'Salamat',
    'TIRED': 'Pagod',
    'UGLY': 'Pangit',
    'WHAT': 'Ano',
    'WHERE': 'Saan',
    'YES': 'Oo',
  };

  static String languageLabel(String language) {
    return language == 'FSL' ? 'Tagalog' : language;
  }

  static String signLabel(String language, String gloss) {
    if (language != 'FSL') return gloss;
    return tagalogLabels[gloss] ?? gloss;
  }
}
