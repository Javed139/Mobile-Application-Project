import '../models/models.dart';

class SearchOutcome {
  final List<Product> results;
  final double? maxPrice;
  final String? color;
  final Category? category;
  final List<String> keywords;
  const SearchOutcome(this.results, this.maxPrice, this.color, this.category, this.keywords);
}

/// On-device natural-language search for English and Roman Urdu queries.
///
/// Pipeline: normalise Roman Urdu to English tokens, extract intent (price cap,
/// colour, product type), then rank catalogue items by weighted match on name,
/// tags, description and category. Replace [search] with an embeddings / LLM
/// call later; the [SearchOutcome] contract can stay the same.
class AiSearchService {
  /// Words that carry no product meaning (English and Roman Urdu).
  static const _stop = {
    'show', 'me', 'a', 'an', 'the', 'for', 'with', 'and', 'of', 'in', 'find', 'i', 'want', 'need', 'looking',
    'please', 'best', 'good', 'some', 'to', 'buy', 'get', 'my', 'rupees', 'rs', 'pkr', 'cheap', 'around', 'about',
    'under', 'below', 'within', 'upto', 'max', 'less', 'than', 'up', 'is', 'are', 'that', 'on', 'have', 'has',
    'space', 'which', 'can', 'fit', 'will', 'one', 'ones',
    // Roman Urdu
    'mujhe', 'mujhay', 'mjhe', 'chahiye', 'chahie', 'chahye', 'chaiye', 'wala', 'wali', 'wale', 'ka', 'ki', 'ke',
    'ko', 'ek', 'aur', 'se', 'kam', 'tak', 'andar', 'mein', 'main', 'hai', 'hain', 'dikhao', 'dikhaye', 'dikhayen',
    'do', 'koi', 'acha', 'achi', 'achha', 'sasta', 'sasti', 'kay', 'liye', 'lye', 'bhi', 'ya', 'par',
  };

  /// Roman Urdu / spelling variants mapped to the English word used in the catalogue.
  static const _normalize = {
    // colours
    'kala': 'black', 'kali': 'black', 'kaala': 'black', 'safed': 'white', 'white': 'white',
    'neela': 'blue', 'neeli': 'blue', 'nila': 'blue', 'lal': 'red', 'laal': 'red', 'gulabi': 'pink',
    'hara': 'green', 'hari': 'green', 'peela': 'yellow', 'peeli': 'yellow', 'bhura': 'brown', 'bhuri': 'brown',
    'sunehri': 'gold', 'chandi': 'silver', 'kaley': 'black',
    // audience
    'bacha': 'kids', 'bachay': 'kids', 'bachon': 'kids', 'bache': 'kids', 'bachcha': 'kids', 'bachchon': 'kids',
    'children': 'kids', 'child': 'kids', 'kid': 'kids', 'junior': 'kids', 'toddler': 'kids',
    'larki': 'girls', 'larkiyon': 'girls', 'girl': 'girls', 'larka': 'boys', 'larkon': 'boys', 'boy': 'boys',
    'aurat': 'ladies', 'aurton': 'ladies', 'khawateen': 'ladies', 'women': 'ladies', 'woman': 'ladies',
    'female': 'ladies', 'lady': 'ladies', 'teenager': 'teen', 'teenage': 'teen', 'teens': 'teen',
    'talib': 'student', 'students': 'student',
    // product words
    'botal': 'bottle', 'bottles': 'bottle', 'bottel': 'bottle', 'pani': 'water', 'thermos': 'bottle', 'flask': 'bottle',
    'tiffin': 'lunch', 'khana': 'lunch', 'lunchbox': 'lunch', 'dabba': 'lunch', 'dibba': 'lunch', 'tiffen': 'lunch',
    'bag': 'bag', 'bags': 'bag', 'baste': 'bag', 'basta': 'bag', 'bastay': 'bag', 'thaila': 'bag',
    'backpacks': 'backpack', 'bagpack': 'backpack', 'bagpacks': 'backpack',
    'handbags': 'handbag', 'purse': 'handbag', 'purses': 'handbag', 'clutches': 'clutch',
    'pouches': 'pouch', 'pencils': 'pencil', 'qalam': 'pencil', 'pencilbox': 'pencil', 'geometry': 'pencil',
    'stationary': 'stationery', 'laptops': 'laptop', 'uni': 'university', 'colleges': 'college',
    'daftar': 'office', 'offices': 'office', 'safar': 'travel', 'travelling': 'travel', 'traveling': 'travel',
    'trolleys': 'trolley', 'suitcases': 'suitcase', 'schools': 'school', 'skool': 'school', 'madrasa': 'school',
    'cartoons': 'cartoon', 'kartoon': 'cartoon', 'kaartoon': 'cartoon', 'wedding': 'wedding', 'shaadi': 'wedding',
    'party': 'party', 'gym': 'gym', 'steel': 'steel', 'insulated': 'insulated', 'garam': 'hot', 'thanda': 'cold',
  };

  static const _colors = [
    'black', 'white', 'red', 'blue', 'green', 'brown', 'grey', 'gray', 'pink', 'navy', 'beige', 'silver',
    'gold', 'yellow', 'orange', 'purple', 'olive', 'tan', 'maroon',
  ];

  /// Product-type words that identify a category. Values are fragments matched
  /// against the category id OR name, so this works with any Firestore ids.
  /// Strong hints restrict results to the category (unless the product name matches).
  static const _strongCategory = {
    'bottle': 'bottle', 'sipper': 'bottle',
    'lunch': 'lunch', 'bento': 'lunch',
    'handbag': 'handbag', 'clutch': 'handbag',
    'pouch': 'pouch', 'stationery': 'pouch', 'pencil': 'pouch',
    'trolley': 'travel', 'duffel': 'travel', 'luggage': 'travel', 'suitcase': 'travel',
    'briefcase': 'office', 'messenger': 'office',
  };

  /// Weaker hints: boost the matching category but never exclude other items.
  static const _softCategory = {
    'backpack': 'backpack', 'hiking': 'backpack', 'trekking': 'backpack',
    'college': 'college', 'university': 'college', 'campus': 'college', 'student': 'college', 'laptop': 'college',
    'office': 'office', 'work': 'office', 'formal': 'office',
    'travel': 'travel', 'trip': 'travel', 'weekender': 'travel',
    'school': 'teen', 'teen': 'teen',
    'ladies': 'handbag', 'wedding': 'handbag', 'party': 'handbag',
  };

  static SearchOutcome search(List<Product> all, List<Category> cats, String query) {
    var q = query.toLowerCase().trim();
    double? maxPrice;

    final capped = RegExp(
      r'(?:under|below|less than|within|upto|up to|max|maximum|budget of)\s*(?:rs\.?|rupees|pkr)?\s*(\d[\d,]*)\s*(k)?',
    ).firstMatch(q);
    final urduCap = RegExp(r'(\d[\d,]*)\s*(k)?\s*(?:rupees|rs|pkr|rupay)?\s*(?:se kam|tak|ke andar|k andar)').firstMatch(q);
    final trailing = RegExp(r'(\d[\d,]*)\s*(k)?\s*(?:rupees|rs|pkr|rupay)').firstMatch(q);
    final m = capped ?? urduCap ?? trailing;
    if (m != null) {
      maxPrice = double.tryParse(m.group(1)!.replaceAll(',', ''));
      if (maxPrice != null && m.group(2) == 'k') maxPrice *= 1000;
      q = q.replaceRange(m.start, m.end, ' ');
    }

    final rawTokens = q.split(RegExp(r'[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
    final catText = {for (final c in cats) c.id: '${c.id} ${c.name}'.toLowerCase()};
    bool inCat(Product p, String frag) => (catText[p.categoryId] ?? p.categoryId.toLowerCase()).contains(frag);
    bool isBag(Product p) => p.name.toLowerCase().contains('bag') || inCat(p, 'bag') || inCat(p, 'backpack');

    String? color;
    String? strongCatId;
    final softCats = <String, int>{};
    final keywords = <String>[];

    for (var t in rawTokens) {
      t = _normalize[t] ?? t;
      if (_colors.contains(t)) {
        color = t;
      } else if (_stop.contains(t) || double.tryParse(t) != null) {
        continue;
      } else {
        if (!keywords.contains(t)) keywords.add(t);
        strongCatId ??= _strongCategory[t];
        final soft = _softCategory[t];
        if (soft != null) softCats[soft] = (softCats[soft] ?? 0) + 1;
      }
    }

    int score(Product p) {
      var s = 0;
      final name = p.name.toLowerCase();
      final desc = p.description.toLowerCase();
      for (final k in keywords) {
        if (k == 'bag') {
          // Generic word: weak signal so it never outranks specific attributes.
          if (isBag(p)) s += 1;
          continue;
        }
        if (name.contains(k)) s += 3;
        if (p.tags.any((t) => t.toLowerCase() == k)) {
          s += 3;
        } else if (p.tags.any((t) => t.toLowerCase().contains(k))) {
          s += 2;
        }
        if (desc.contains(k)) s += 1;
        final sc = _strongCategory[k];
        final so = _softCategory[k];
        if (sc != null && inCat(p, sc)) s += 4;
        if (so != null && inCat(p, so)) s += 2;
      }
      return s;
    }

    final bagOnly = keywords.every((k) => k == 'bag');

    final results = all.where((p) {
      if (maxPrice != null && p.price > maxPrice) return false;
      if (color != null &&
          !p.colors.any((c) => c.toLowerCase() == color || (color == 'gray' && c.toLowerCase() == 'grey'))) {
        return false;
      }
      if (keywords.isEmpty) return true;
      if (bagOnly) return isBag(p) || inCat(p, 'handbag');
      if (score(p) == 0) return false;
      if (strongCatId != null && !inCat(p, strongCatId) && !keywords.any((k) => p.name.toLowerCase().contains(k) && _strongCategory[k] != null)) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        final c = score(b).compareTo(score(a));
        return c != 0 ? c : b.rating.compareTo(a.rating);
      });

    String? bestCatId = strongCatId;
    if (bestCatId == null && softCats.isNotEmpty) {
      bestCatId = (softCats.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    }
    Category? cat;
    for (final c in cats) {
      if (bestCatId != null && catText[c.id]!.contains(bestCatId)) cat ??= c;
    }
    final hasIntent = keywords.isNotEmpty || color != null || maxPrice != null;
    return SearchOutcome(hasIntent ? results : <Product>[], maxPrice, color, cat, keywords);
  }
}
