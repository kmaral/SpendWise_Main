import '../data/brands.dart';
import '../data/ready_categories.dart';
import '../models/models.dart';
import 'online_orders.dart';

/// Which logo something has: a company's (`brands/amazon`) or, for what is no
/// company, a picture (`pictures/groceries`). Both are files in assets.
abstract final class Logos {
  /// The one chosen for [c], or else what goes with its name. Null when
  /// nothing does; its first letter is shown then.
  static String? of(Category c) => c.logo ?? named(c.name, was: c.icon);

  static final _found = <(String, String), String?>{};

  /// [was] is the name of the icon it had before there were logos.
  static String? named(String name, {String was = ''}) {
    if (ReadyCategory.named(name) case final ready?) return ready.logo;
    if (company(name) case final brand?) return 'brands/$brand';
    return _found.putIfAbsent((name, was), () {
      final picture = _picture(name) ?? _picture(_words(was));
      return picture == null ? null : 'pictures/$picture';
    });
  }

  /// The company [name] is named after, if any.
  static String? company(String name) {
    final store = OnlineStores.inText(name);
    return (store == null ? null : storeLogos[store.original ?? store.name]) ??
        _companies[name.trim().toLowerCase()];
  }

  // Only by its full name: "Union" or "Gold" is no bank or broker.
  static final _companies = {
    for (final MapEntry(key: id, value: names) in brandNames.entries)
      for (final name in names) name.toLowerCase(): id,
    for (final MapEntry(key: name, value: id) in serviceLogos.entries)
      name.toLowerCase(): id,
  };

  /// "GasStation" is "gas station".
  static String _words(String icon) =>
      icon.replaceAllMapped(RegExp('(?<=[a-z])[A-Z]'), (m) => ' ${m[0]}');

  static String? _picture(String text) {
    for (final (words, picture) in _likely) {
      if (words.hasMatch(text)) return picture;
    }
    return null;
  }

  /// The first that fits counts, so the more exact ones come first.
  static final _likely = [
    for (final (words, picture) in const [
      (r'uncategori[sz]ed|split pending', 'uncategorized'),
      (r'(home|housing) loan|mortgage', 'home_loan'),
      (r'credit ?card|card (bill|payment)', 'credit_card'),
      (r'\bemis?\b', 'emi'),
      (r'loan|borrow|\blend|\bdebt|liabilit|partnership', 'loan'),
      (r'grocer|\bration|kirana|vegetable|provision|\bmart\b', 'groceries'),
      (r'fast ?food|burger|snack|pizza|street food', 'fast_food'),
      (r'\btea\b|\bchai', 'tea'),
      (r'coffee|\bcafe', 'coffee'),
      (r'\bfruit', 'fruit'),
      (r'\bmilk|dairy', 'milk'),
      (r'\bpets?\b|\bdogs?\b|\bcats?\b|\bvet\b', 'pets'),
      (r'restaurant|\bdin(e|ing)\b|eating out|utensils', 'restaurant'),
      (r'food|breakfast|lunch|dinner|\bmeal|tiffin|kitchen|bakery', 'food'),
      (r'cloth|apparel|\bdress|fashion|footwear|\bshoe', 'clothes'),
      (r'beauty|cosmetic|make ?up|\bspa\b|personal care', 'beauty'),
      (r'\bhair|\bsaloo?n|parlou?r|barber', 'haircut'),
      (r'rental', 'rental_income'),
      (r'\brent\b', 'rent'),
      (r'\bgold|jewel|silver|diamond', 'gold'),
      (r'furniture|\bsofa|appliance|\bchair|bedroom', 'furniture'),
      (r'medicine|pharma|medication|tablet|vaccin', 'medicine'),
      (r'hospital|clinic|surgery', 'hospital'),
      (r'health|medical|doctor|dental|dentist', 'health'),
      (r'\bgym\b|fitness|\byoga|workout|meditation', 'fitness'),
      (r'laundry|dry clean|ironing|\bmaid|cleaning', 'laundry'),
      (r'home service|repair|mainten|plumb|handyman|carpent', 'repairs'),
      (r'rickshaw|\bauto\b', 'auto'),
      (r'electric|power bill|current bill', 'electricity'),
      (r'gas ?station|petrol|diesel|\bfuel|\bcng\b', 'fuel'),
      (r'\bgas\b|\blpg\b|cylinder', 'gas'),
      (r'water', 'water'),
      (r'internet|wi-?fi|broadband|router', 'internet'),
      (r'mobile|phone|recharge|telecom|landline', 'mobile'),
      (r'\btv\b|\bdth\b|\bcable', 'tv'),
      (r'\btaxi|\bcabs?\b', 'taxi'),
      (r'\bbus\b|shuttle|transport|commut', 'bus'),
      (r'\btrain\b|metro|railway|subway', 'train'),
      (r'flight|\bair ?(travel|fare|ticket)|plane', 'flight'),
      (r'\bbike|motor|two.?wheeler|scooter|\bcycl', 'bike'),
      (r'\bcars?\b|vehicle|parking|\btolls?\b|fastag|garage', 'car'),
      (r'\bhotel|lodging', 'hotel'),
      (r'travel|\btrips?\b|vacation|holiday|\btour|luggage', 'travel'),
      (r'educat|school|college|tuition|\bcourse|\bexam|\bfees\b', 'education'),
      (r'\bbook|stationer|library', 'books'),
      (r'movie|cinema|entertain|theat(er|re)|subscription|\bott\b', 'movies'),
      (r'\bmusic|\bsong|headphone|concert', 'music'),
      (r'\bgam(es?|ing)\b', 'games'),
      (r'\bsport|cricket|football|swimming', 'sports'),
      (r'\bparty|parties|celebrat|birthday|wedding|marriage|\bevent', 'party'),
      (r'\bgift|present\b', 'gift'),
      (r'\bbab(y|ies)|\bchild|\bkids?\b', 'baby'),
      (r'temple|\bpoo?ja|worship|religio|church|mosque', 'worship'),
      (r'donat|charity|\bngo\b', 'donation'),
      (r'flower|\bgarden', 'flowers'),
      (r'festival|diwali|\bholi\b|\beid\b|christmas', 'festival'),
      (r'family|parents|friend|relative|\bwife|husband', 'family'),
      (r'salary|\bwages?\b|stipend|pay ?check|briefcase|\bjob\b', 'salary'),
      (r'freelanc|consult|laptop|computer|side (income|hustle)', 'freelance'),
      (r'business|office|corporate|company', 'business'),
      (r'\bbonus|incentive|\baward|\bprize|commission|reward', 'bonus'),
      (r'refund|cash ?back|reimburs|\breturn(ed)?\b', 'refund'),
      (r'\binterest', 'interest'),
      (r'\binsur|premium|\bpolicy|\blic\b', 'insurance'),
      (r'pension|retire|\bnps\b|\bepf\b|provident', 'retirement'),
      (
        r'dividend|invest|\bstocks?\b|\bshares?\b|mutual|\bsips?\b',
        'investment',
      ),
      (r'equity|trading|trending|returns|\bprofit', 'investment'),
      (r'saving|deposit|\bfd\b|\brd\b|\bppf\b', 'savings'),
      (r'\btax|\bgst\b|penalt|\blegal|\bfines?\b', 'tax'),
      (r'property|real estate|\bland\b|\bplot\b|construction', 'property'),
      (r'\bfarm|agricult|\bcrop', 'farming'),
      (r'\bupi\b', 'upi'),
      (r'transfer|exchange', 'transfer'),
      (r'\bbank|\batm\b|charges', 'bank'),
      (r'\bcash|\bmoney|wallet|rupee|income|earning|payments?\b', 'cash'),
      (r'\bbills?\b|receipt|utilit|invoice', 'bills'),
      (r'\bshop|purchase|\bmall\b|\bstore', 'shopping'),
      (r'\bhome|\bhouse|apartment', 'home'),
      (r'\bothers?\b|\bmisc|general|unknown', 'other'),
    ])
      (RegExp(words, caseSensitive: false), picture),
  ];
}
