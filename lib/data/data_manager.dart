import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/firebase_service.dart';

class DataManager {
  static bool _useFirebase =
      true; // Toggle this to switch between Firebase and local storage

  // Set Firebase usage mode
  static void setFirebaseMode(bool enabled) {
    _useFirebase = enabled;
  }

  /// Uses local storage if Firebase couldn't start at all. Otherwise it was
  /// one failed request: switching would show an empty app and keep whatever
  /// is added next where it isn't found again.
  static void _fallBack(Object error) {
    if (Firebase.apps.isNotEmpty) throw error;
    _useFirebase = false;
  }

  /// An empty answer can also mean the phone is offline. Saving the defaults
  /// then would overwrite the user's own once it's back.
  static Future<List<T>> _orDefaults<T>(
    List<T> found,
    Future<List<T>> Function() read,
    List<T> defaults,
    Future<void> Function(List<T>) save,
  ) async {
    if (found.isNotEmpty) return found;
    if (!await FirebaseService.isReachable()) return defaults;
    final again = await read();
    if (again.isNotEmpty) return again;
    await save(defaults);
    return defaults;
  }

  /// Goes up when something was brought back or added outside the page that is
  /// open, so pages with a list of their own load it again.
  static final changes = ValueNotifier(0);

  /// Whether an empty answer means there is nothing, rather than that the
  /// server couldn't be asked.
  static Future<bool> canTrustReads() async {
    if (!_useFirebase) return true;
    final network = await Connectivity().checkConnectivity();
    if (network.every((n) => n == ConnectivityResult.none)) return false;
    return FirebaseService.isReachable();
  }

  /// Everything the app keeps, by the name it is stored under.
  static const collections = [
    'transactions',
    'categories',
    'accounts',
    'creditCards',
    'loans',
    'paymentMethods',
    'investments',
  ];

  /// The records of [collection] exactly as stored. Fails when they can't be
  /// read, unlike the reads below.
  static Future<List<Map<String, dynamic>>> readStored(
    String collection,
  ) async {
    if (_useFirebase) return FirebaseService.readStored(collection);
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final e in json.decode(prefs.getString(collection) ?? '[]') as List)
        e as Map<String, dynamic>,
    ];
  }

  /// Makes [collection] hold these records and no others.
  static Future<void> replaceStored(
    String collection,
    List<Map<String, dynamic>> records,
  ) async {
    if (_useFirebase) {
      return FirebaseService.replaceStored(collection, records);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(collection, json.encode(records));
  }

  // Transactions
  static Future<List<Transaction>> getTransactions() async {
    if (_useFirebase) {
      try {
        final result = await FirebaseService.getTransactions();
        return result.cast<Transaction>();
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('transactions');
    if (data == null) return [];
    return (json.decode(data) as List)
        .map((e) => Transaction.fromJson(e))
        .toList();
  }

  static Future<void> saveTransactions(List<Transaction> transactions) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveTransactions(transactions);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'transactions',
      json.encode(transactions.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> saveTransaction(Transaction transaction) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveTransaction(transaction);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final transactions = await getTransactions();
    final index = transactions.indexWhere((t) => t.id == transaction.id);
    if (index == -1) {
      transactions.add(transaction);
    } else {
      transactions[index] = transaction;
    }
    await saveTransactions(transactions);
  }

  /// Whether data currently lives in Firestore (which needs a connection to
  /// confirm writes) rather than on this device.
  static bool get usesFirebase => _useFirebase;

  /// Adds [transactions], leaving existing ones untouched.
  static Future<void> addTransactions(List<Transaction> transactions) async {
    if (_useFirebase) {
      // Firestore allows at most 500 writes per batch.
      for (var i = 0; i < transactions.length; i += 400) {
        await FirebaseService.saveTransactions(
          transactions.skip(i).take(400).toList(),
        );
      }
      return;
    }
    await saveTransactions([...await getTransactions(), ...transactions]);
  }

  /// Saves changes to existing [transactions]. Ones deleted meanwhile from
  /// local storage stay deleted.
  static Future<void> updateTransactions(List<Transaction> transactions) async {
    if (_useFirebase) return addTransactions(transactions);
    final byId = {for (final t in transactions) t.id: t};
    await saveTransactions([
      for (final t in await getTransactions()) byId[t.id] ?? t,
    ]);
  }

  static Future<void> deleteTransaction(String id) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteTransaction(id);
        return;
      } catch (e) {
        print('Firebase error deleting transaction: $e');
        _fallBack(e);
      }
    }

    final transactions = await getTransactions();
    transactions.removeWhere((t) => t.id == id);
    await saveTransactions(transactions);
  }

  static Stream<List<Transaction>>? watchTransactions() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchTransactions().map(
          (list) => list.cast<Transaction>(),
        );
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // Categories
  static Future<List<Category>> getCategories() async {
    if (_useFirebase) {
      try {
        return await _orDefaults(
          await FirebaseService.getCategories(),
          FirebaseService.getCategories,
          _defaultCategories(),
          FirebaseService.saveCategories,
        );
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('categories');
    if (data == null) {
      final defaults = _defaultCategories();
      await saveCategories(defaults);
      return defaults;
    }
    return (json.decode(data) as List)
        .map((e) => Category.fromJson(e))
        .toList();
  }

  /// Saves one new category without rewriting the others.
  static Future<void> addCategory(Category category) async {
    if (_useFirebase) return FirebaseService.saveCategory(category);
    await saveCategories([...await getCategories(), category]);
  }

  /// Saves several new ones together.
  static Future<void> addCategories(List<Category> categories) async {
    if (_useFirebase) return FirebaseService.saveCategories(categories);
    await saveCategories([...await getCategories(), ...categories]);
  }

  /// Saves [category] over the one with the same id. If it was renamed, its
  /// transactions go along; they refer to it by name.
  static Future<void> updateCategory(Category old, Category category) async {
    if (_useFirebase) {
      await FirebaseService.saveCategory(category);
    } else {
      await saveCategories([
        for (final c in await getCategories()) c.id == category.id ? category : c,
      ]);
    }
    if (old.name == category.name) return;
    final affected = [
      for (final t in await getTransactions())
        if (t.category == old.name && t.type == old.type)
          t.copyWith(category: category.name),
    ];
    if (affected.isNotEmpty) await updateTransactions(affected);
  }

  static Future<void> deleteCategory(String id) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteCategory(id);
        return;
      } catch (e) {
        print('Firebase error deleting category: $e');
        _fallBack(e);
      }
    }

    final categories = await getCategories();
    categories.removeWhere((c) => c.id == id);
    await saveCategories(categories);
  }

  static Future<void> saveCategories(List<Category> categories) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveCategories(categories);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'categories',
      json.encode(categories.map((e) => e.toJson()).toList()),
    );
  }

  static Stream<List<Category>>? watchCategories() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchCategories();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // Loans
  static Future<List<Loan>> getLoans() async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getLoans();
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('loans');
    if (data == null) return [];
    return (json.decode(data) as List).map((e) => Loan.fromJson(e)).toList();
  }

  static Future<void> saveLoans(List<Loan> loans) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveLoans(loans);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'loans',
      json.encode(loans.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> saveLoan(Loan loan) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveLoan(loan);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final loans = await getLoans();
    final index = loans.indexWhere((l) => l.id == loan.id);
    if (index >= 0) {
      loans[index] = loan;
    } else {
      loans.add(loan);
    }
    await saveLoans(loans);
  }

  static Future<void> deleteLoan(String loanId) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteLoan(loanId);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final loans = await getLoans();
    loans.removeWhere((l) => l.id == loanId);
    await saveLoans(loans);
  }

  static Stream<List<Loan>>? watchLoans() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchLoans();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // Credit Cards
  static Future<List<CreditCard>> getCreditCards() async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getCreditCards();
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('creditCards');
    if (data == null) return [];
    return (json.decode(data) as List)
        .map((e) => CreditCard.fromJson(e))
        .toList();
  }

  static Future<void> saveCreditCards(List<CreditCard> cards) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveCreditCards(cards);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'creditCards',
      json.encode(cards.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> saveCreditCard(CreditCard card) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveCreditCard(card);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final cards = await getCreditCards();
    final index = cards.indexWhere((c) => c.id == card.id);
    if (index >= 0) {
      cards[index] = card;
    } else {
      cards.add(card);
    }
    await saveCreditCards(cards);
  }

  static Future<void> deleteCreditCard(String cardId) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteCreditCard(cardId);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final cards = await getCreditCards();
    cards.removeWhere((c) => c.id == cardId);
    await saveCreditCards(cards);
  }

  static Stream<List<CreditCard>>? watchCreditCards() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchCreditCards();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // Accounts
  static Future<List<Account>> getAccounts() async {
    if (_useFirebase) {
      try {
        return await _orDefaults(
          await FirebaseService.getAccounts(),
          FirebaseService.getAccounts,
          _defaultAccounts(),
          FirebaseService.saveAccounts,
        );
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('accounts');
    if (data == null) {
      final defaults = _defaultAccounts();
      await saveAccounts(defaults);
      return defaults;
    }
    return (json.decode(data) as List).map((e) => Account.fromJson(e)).toList();
  }

  static Future<void> saveAccounts(List<Account> accounts) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveAccounts(accounts);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'accounts',
      json.encode(accounts.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> saveAccount(Account account) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveAccount(account);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final accounts = await getAccounts();
    final index = accounts.indexWhere((a) => a.id == account.id);
    if (index >= 0) {
      accounts[index] = account;
    } else {
      accounts.add(account);
    }
    await saveAccounts(accounts);
  }

  /// The account new transactions start with: the one marked as default, or
  /// else the first.
  static Account? usualAccount(List<Account> accounts) =>
      accounts.where((a) => a.isDefault).firstOrNull ?? accounts.firstOrNull;

  /// Saves [account]. There is one default, so another stops being it.
  static Future<void> saveAccountAsOnlyDefault(Account account) async {
    await saveAccount(account);
    if (!account.isDefault) return;
    for (final other in await getAccounts()) {
      if (other.isDefault && other.id != account.id) {
        await saveAccount(other..isDefault = false);
      }
    }
  }

  static Future<void> deleteAccount(String accountId) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteAccount(accountId);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    // For local storage, need to update the list
    final accounts = await getAccounts();
    accounts.removeWhere((a) => a.id == accountId);
    await saveAccounts(accounts);
  }

  static Stream<List<Account>>? watchAccounts() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchAccounts();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // Payment Methods
  static Future<List<PaymentMethod>> getPaymentMethods() async {
    if (_useFirebase) {
      try {
        return await _orDefaults(
          await FirebaseService.getPaymentMethods(),
          FirebaseService.getPaymentMethods,
          _defaultPaymentMethods(),
          FirebaseService.savePaymentMethods,
        );
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('paymentMethods');
    if (data == null) {
      final defaults = _defaultPaymentMethods();
      await savePaymentMethods(defaults);
      return defaults;
    }
    return (json.decode(data) as List)
        .map((e) => PaymentMethod.fromJson(e))
        .toList();
  }

  static Future<void> savePaymentMethods(List<PaymentMethod> methods) async {
    if (_useFirebase) {
      try {
        await FirebaseService.savePaymentMethods(methods);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'paymentMethods',
      json.encode(methods.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> savePaymentMethod(PaymentMethod method) async {
    if (_useFirebase) return FirebaseService.savePaymentMethod(method);
    await savePaymentMethods([
      for (final m in await getPaymentMethods())
        if (m.id != method.id) m,
      method,
    ]);
  }

  static Future<void> deletePaymentMethod(String id) async {
    // Saving the list without it would leave it in Firestore.
    if (_useFirebase) return FirebaseService.deletePaymentMethod(id);
    await savePaymentMethods([
      for (final m in await getPaymentMethods())
        if (m.id != id) m,
    ]);
  }

  static Stream<List<PaymentMethod>>? watchPaymentMethods() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchPaymentMethods();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  static List<Account> _defaultAccounts() => [
    Account(id: '1', name: 'Cash', type: 'cash', balance: 0),
    Account(
      id: '2',
      name: 'Savings Account',
      type: 'bank',
      balance: 0,
      bankName: 'My Bank',
      accountNumber: null,
      ifscCode: null,
      debitCardNumber: null,
      debitCardExpiry: null,
    ),
  ];

  static List<PaymentMethod> _defaultPaymentMethods() => [
    PaymentMethod(id: '1', name: 'Cash', type: 'cash'),
  ];

  static List<Category> _defaultCategories() => [
    // Expense categories
    Category(
      id: '1',
      name: 'Groceries',
      icon: 'ShoppingCart',
      color: '#4CAF50',
      iconCode: 0xe59c,
      colorValue: 0xFF4CAF50,
      budgetLimit: 5000,
      type: 'expense',
    ),
    Category(
      id: '2',
      name: 'Rent',
      icon: 'Home',
      color: '#2196F3',
      iconCode: 0xe88a,
      colorValue: 0xFF2196F3,
      budgetLimit: 15000,
      type: 'expense',
    ),
    Category(
      id: '3',
      name: 'Entertainment',
      icon: 'Movie',
      color: '#9C27B0',
      iconCode: 0xe8da,
      colorValue: 0xFF9C27B0,
      budgetLimit: 3000,
      type: 'expense',
    ),
    Category(
      id: '4',
      name: 'Transport',
      icon: 'Car',
      color: '#FF9800',
      iconCode: 0xe531,
      colorValue: 0xFFFF9800,
      budgetLimit: 2000,
      type: 'expense',
    ),
    Category(
      id: '5',
      name: 'Food',
      icon: 'UtensilsCrossed',
      color: '#F44336',
      iconCode: 0xe56c,
      colorValue: 0xFFF44336,
      budgetLimit: 4000,
      type: 'expense',
    ),
    Category(
      id: '6',
      name: 'Bills',
      icon: 'Receipt',
      color: '#795548',
      iconCode: 0xe8b0,
      colorValue: 0xFF795548,
      budgetLimit: 3000,
      type: 'expense',
    ),
    Category(
      id: '7',
      name: 'Shopping',
      icon: 'ShoppingCart',
      color: '#E91E63',
      iconCode: 0xe8cb,
      colorValue: 0xFFE91E63,
      budgetLimit: 5000,
      type: 'expense',
    ),
    Category(
      id: '8',
      name: 'Health',
      icon: 'MedicalServices',
      color: '#009688',
      iconCode: 0xf03d5,
      colorValue: 0xFF009688,
      budgetLimit: 3000,
      type: 'expense',
    ),
    // Income categories
    Category(
      id: '101',
      name: 'Salary',
      icon: 'Briefcase',
      color: '#10B981',
      iconCode: 0xe8d0,
      colorValue: 0xFF10B981,
      type: 'income',
    ),
    Category(
      id: '102',
      name: 'Freelance',
      icon: 'Laptop',
      color: '#3B82F6',
      iconCode: 0xe30a,
      colorValue: 0xFF3B82F6,
      type: 'income',
    ),
    Category(
      id: '103',
      name: 'Investment',
      icon: 'TrendingUp',
      color: '#8B5CF6',
      iconCode: 0xe926,
      colorValue: 0xFF8B5CF6,
      type: 'income',
    ),
    Category(
      id: '104',
      name: 'Business',
      icon: 'Business',
      color: '#06B6D4',
      iconCode: 0xe0af,
      colorValue: 0xFF06B6D4,
      type: 'income',
    ),
    Category(
      id: '105',
      name: 'Gift',
      icon: 'Gift',
      color: '#EC4899',
      iconCode: 0xe5c6,
      colorValue: 0xFFEC4899,
      type: 'income',
    ),
    Category(
      id: '106',
      name: 'Bonus',
      icon: 'Stars',
      color: '#F59E0B',
      iconCode: 0xe838,
      colorValue: 0xFFF59E0B,
      type: 'income',
    ),
    Category(
      id: '107',
      name: 'Refund',
      icon: 'Refund',
      color: '#14B8A6',
      iconCode: 0xe8d4,
      colorValue: 0xFF14B8A6,
      type: 'income',
    ),
    Category(
      id: '108',
      name: 'Transfer',
      icon: 'CompareArrows',
      color: '#6366F1',
      iconCode: 0xe8d5,
      colorValue: 0xFF6366F1,
      type: 'income',
    ),
    Category(
      id: '109',
      name: 'Other Income',
      icon: 'AttachMoney',
      color: '#22C55E',
      iconCode: 0xe147,
      colorValue: 0xFF22C55E,
      type: 'income',
    ),
  ];

  // Investments
  static Future<List<Investment>> getInvestments() async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getInvestments();
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('investments');
    if (data == null) return [];
    return (json.decode(data) as List)
        .map((e) => Investment.fromJson(e))
        .toList();
  }

  static Future<void> saveInvestment(Investment investment) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveInvestment(investment);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }
    final investments = await getInvestments();
    final index = investments.indexWhere((i) => i.id == investment.id);
    if (index >= 0) {
      investments[index] = investment;
    } else {
      investments.add(investment);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'investments',
      json.encode(investments.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> deleteInvestment(String id) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteInvestment(id);
        return;
      } catch (e) {
        print('Firebase error, falling back to local storage: $e');
        _fallBack(e);
      }
    }
    final investments = await getInvestments();
    investments.removeWhere((i) => i.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'investments',
      json.encode(investments.map((e) => e.toJson()).toList()),
    );
  }

  static Stream<List<Investment>>? watchInvestments() {
    if (_useFirebase) {
      try {
        return FirebaseService.watchInvestments();
      } catch (e) {
        print('Firebase streaming error: $e');
        return null;
      }
    }
    return null;
  }

  // User Profile Management
  static Future<UserProfile?> getUserProfile(String userId) async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getUserProfile(userId);
      } catch (e) {
        print('Firebase error getting user profile: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('user_profile_$userId');
    if (data == null) return null;
    return UserProfile.fromMap(json.decode(data));
  }

  static Future<void> saveUserProfile(UserProfile profile) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveUserProfile(profile);
        return;
      } catch (e) {
        print('Firebase error saving user profile: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'user_profile_${profile.id}',
      json.encode(profile.toMap()),
    );
  }

  // Group Management
  static Future<Group?> getGroup(String groupId) async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getGroup(groupId);
      } catch (e) {
        print('Firebase error getting group: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('group_$groupId');
    if (data == null) return null;
    return Group.fromMap(json.decode(data));
  }

  static Future<void> saveGroup(Group group) async {
    if (_useFirebase) {
      try {
        await FirebaseService.saveGroup(group);
        return;
      } catch (e) {
        print('Firebase error saving group: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('group_${group.id}', json.encode(group.toMap()));

    // Also store in group list
    final groupsList = await _getGroupsList();
    if (!groupsList.contains(group.id)) {
      groupsList.add(group.id);
      await prefs.setString('groups_list', json.encode(groupsList));
    }
  }

  static Future<void> deleteGroup(String groupId) async {
    if (_useFirebase) {
      try {
        await FirebaseService.deleteGroup(groupId);
        return;
      } catch (e) {
        print('Firebase error deleting group: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('group_$groupId');

    final groupsList = await _getGroupsList();
    groupsList.remove(groupId);
    await prefs.setString('groups_list', json.encode(groupsList));
  }

  static Future<Group?> getGroupByInviteCode(String inviteCode) async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getGroupByInviteCode(inviteCode);
      } catch (e) {
        print('Firebase error getting group by invite code: $e');
      }
    }

    // Local storage: search through all groups
    final groupsList = await _getGroupsList();
    for (final groupId in groupsList) {
      final group = await getGroup(groupId);
      if (group != null && group.inviteCode == inviteCode) {
        return group;
      }
    }
    return null;
  }

  static Future<List<Group>> getUserGroups(String userId) async {
    if (_useFirebase) {
      try {
        return await FirebaseService.getUserGroups(userId);
      } catch (e) {
        print('Firebase error getting user groups: $e');
      }
    }

    // Local storage: search through all groups
    final groupsList = await _getGroupsList();
    final userGroups = <Group>[];
    for (final groupId in groupsList) {
      final group = await getGroup(groupId);
      if (group != null && group.hasMember(userId)) {
        userGroups.add(group);
      }
    }
    return userGroups;
  }

  static Future<List<String>> _getGroupsList() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('groups_list');
    if (data == null) return [];
    return (json.decode(data) as List).cast<String>();
  }
}
