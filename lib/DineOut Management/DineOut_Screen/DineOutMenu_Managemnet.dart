import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:maamaaspartner/Api/food_authservice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../Models/food&beverages/dish.dart';
import '../../Models/food&beverages/orders_model.dart';
import '../../widgets_helper/Home_screen_1.dart';
import '../../widgets_helper/food/utils.dart';
import '../DineOut_Services/DineOutAuthService.dart';
import 'TableCart/screens/table_cart_screen.dart';

// ─── Design Tokens ────────────────────────────────────────────────────────────
class AppColors {
  static const bg = Color(0xFFF5F6FA);
  static const surface = Color(0xFFFFFFFF);
  static const card = Color(0xFFFFFFFF);
  static const cardAlt = Color(0xFFF8F9FF);
  static const border = Color(0xFFE8E9F0);
  static const borderLight = Color(0xFFF0F1F8);
  static const accent = Color(0xFFE66D33);
  static const accentLight = Color(0xFFF5E6FA);
  static const accentBlue = Color(0xFF4F8EF7);
  static const accentBlueLight = Color(0xFFE8F0FE);
  static const accentGreen = Color(0xFF2ECC71);
  static const accentGreenLight = Color(0xFFE8F8F0);
  static const accentRed = Color(0xFFE74C3C);
  static const accentRedLight = Color(0xFFFEECEB);
  static const accentOrange = Color(0xFFF39C12);
  static const textPrimary = Color(0xFF1A1A2E);
  static const textSecondary = Color(0xFF6B6B8A);
  static const textMuted = Color(0xFFAAAAAC);
  static const vegGreen = Color(0xFF27AE60);
  static const nonVegRed = Color(0xFFE74C3C);
  static const shadow = Color(0x0D000000);
  static const shadowMd = Color(0x14000000);
}

enum MenuVertical { food, catering }

enum VegFilter { all, veg, nonVeg }

class PendingItem {
  final int itemId;
  final int dishId;
  int quantity;
  int confirmedQty;

  PendingItem({
    required this.itemId,
    required this.dishId,
    required this.quantity,
    required this.confirmedQty,
  });

  int get newQty => (quantity - confirmedQty).clamp(0, quantity);
}

class PendingCartItems {
  static final Map<int, Map<int, PendingItem>> _store = {};

  static void set({
    required int bookingId,
    required int itemId,
    required int dishId,
    required int quantity,
    required int confirmedQty,
  }) {
    _store[bookingId] ??= {};
    _store[bookingId]![itemId] = PendingItem(
      itemId: itemId,
      dishId: dishId,
      quantity: quantity,
      confirmedQty: confirmedQty,
    );
  }

  static void remove({required int bookingId, required int itemId}) {
    _store[bookingId]?.remove(itemId);
  }

  static List<PendingItem> getAll(int bookingId) {
    return _store[bookingId]?.values.toList() ?? [];
  }

  static void clearBooking(int bookingId) {
    _store.remove(bookingId);
  }

  static bool has(int bookingId) {
    return (_store[bookingId]?.isNotEmpty) ?? false;
  }
}

// ─── Main Widget ──────────────────────────────────────────────────────────────
class DineOutMenu_Managemnet extends StatefulWidget {
  final int? bookingId;
  final String? tableCode;
  final int? userId;

  const DineOutMenu_Managemnet({
    super.key,
    this.bookingId,
    this.tableCode,
    this.userId,
  });

  @override
  State<DineOutMenu_Managemnet> createState() => _Menu_ManagemnetState();
}

class _Menu_ManagemnetState extends State<DineOutMenu_Managemnet>
    with TickerProviderStateMixin {
  int selectedTabIndex = 0;
  VegFilter _vegFilter = VegFilter.all;
  OrderType selectedOrderType = OrderType.DINE_IN;
  int _cartItemCount = 0;
  MenuVertical _selectedVertical = MenuVertical.food;
  int? selectedParentId;

  int selectedCategoryIndex = 0;

  /// Selected main category dishId
  int? selectedCategoryDishId;

  /// Selected main category categoryId
  int? selectedCategoryId;

  /// Selected subcategory dishId
  int? selectedSubCategoryDishId;

  /// Selected subcategory categoryId
  int? selectedSubCategoryId;
  List<Dish> _allCategories = []; // root categories
  List<Dish> _menuItems = [];

  final TextEditingController searchController = TextEditingController();
  String searchQuery = '';

  final ScrollController _scrollController = ScrollController();
  bool _appBarVisible = true;
  double _lastScrollOffset = 0;

  Future<List<Dish>>? _categoriesFuture;
  Future<List<Dish>>? _dishFuture;
  List<Dish> _cachedDishes = [];

  late AnimationController _fabAnimController;
  late Animation<double> _fabAnim;

  // Dishes, subcategories: must be explicitly enabled
  bool _isEnabled(Dish d) => d.menuStatus?.toLowerCase() == 'enable';

  // Root categories: your log showed menuStatus=null for them, so null is allowed.
  // Only an explicit non-enabled value (e.g. "Disable") hides the category.
  bool _isCategoryEnabled(Dish d) =>
      d.menuStatus == null || d.menuStatus!.toLowerCase() == 'enable';

  bool _isOutOfStock(Dish d) =>
      d.stock?.toLowerCase() == 'out_of_stock' || d.balanceQuantity <= 0;

  @override
  void initState() {
    super.initState();

    _fabAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fabAnim = CurvedAnimation(
      parent: _fabAnimController,
      curve: Curves.elasticOut,
    );

    _loadCartCount();
    _setupCartListener();
    searchController.addListener(_onSearchChanged);
    _scrollController.addListener(_onScroll);

    _categoriesFuture = food_authservice.fetchParentCategories().then((list) {
      _allCategories = list;
      return list;
    });

    _dishFuture = _categoriesFuture!.then((_) {
      return food_authservice
          .fetchFilteredDishes(searchQuery: '', filterByMenuStatus: true)
          .then((list) {
            _cachedDishes = list;
            _menuItems = list; // full hierarchy, set once
            if (mounted) setState(() {}); // so the subcategory row can rebuild
            return list;
          });
    });
  }

  void _onScroll() {
    final offset = _scrollController.offset;
    final scrollingDown = offset > _lastScrollOffset + 2;
    final scrollingUp = offset < _lastScrollOffset - 2;
    _lastScrollOffset = offset;
    if (scrollingDown && _appBarVisible) {
      setState(() => _appBarVisible = false);
    } else if (scrollingUp && !_appBarVisible) {
      setState(() => _appBarVisible = true);
    }
  }

  void _onSearchChanged() {
    setState(() {
      searchQuery = searchController.text.toLowerCase().replaceAll(' ', '');
    });
    if (_selectedVertical == MenuVertical.food && selectedTabIndex == 0) {
      _refreshDishFuture();
    }
  }

  Future<void> _loadCartCount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final vendorId = prefs.getInt('vendorId') ?? 0;
      final bookingId = widget.bookingId ?? 0;

      final cart = await DineoutAuthService.fetchCartByBooking(
        vendorId: vendorId,
        bookingId: bookingId,
      );

      if (cart != null && mounted) {
        final count = cart.cartItems.fold(
          0,
          (sum, item) => sum + item.quantity,
        );
        setState(() => _cartItemCount = count);
        Utils.itemCount.value = count;
        if (count > 0) _fabAnimController.forward();
      } else {
        if (mounted) setState(() => _cartItemCount = 0);
        Utils.itemCount.value = 0;
      }
    } catch (e) {
      if (mounted) setState(() => _cartItemCount = 0);
      Utils.itemCount.value = 0;
    }
  }

  void _setupCartListener() {
    Utils.itemCount.addListener(() {
      if (mounted) {
        setState(() => _cartItemCount = Utils.itemCount.value);
        if (Utils.itemCount.value > 0) {
          _fabAnimController.forward();
        } else {
          _fabAnimController.reverse();
        }
      }
    });
  }

  @override
  void dispose() {
    searchController.dispose();
    _scrollController.dispose();
    _fabAnimController.dispose();
    super.dispose();
  }

  void onTabSelect(int index) {
    setState(() {
      selectedTabIndex = index;
      if (index != 0) {
        selectedCategoryIndex = 0;
        selectedParentId = null;
      }
    });
    if (index == 0 && _selectedVertical == MenuVertical.food) {
      _refreshDishFuture();
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }
  }

  void onCategoryTap(int index, int? categoryDishId, int? categoryId) {
    setState(() {
      selectedCategoryIndex = index;

      // Main category selection
      selectedCategoryDishId = categoryDishId;
      selectedCategoryId = categoryId;

      // Whenever main category changes,
      // clear previously selected subcategory.
      selectedSubCategoryDishId = null;
      selectedSubCategoryId = null;
    });

    if (_selectedVertical == MenuVertical.food && selectedTabIndex == 0) {
      _refreshDishFuture();
    }
  }

  void _navigateBackToHome() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeWrapper()),
      );
    }
  }

  void _refreshDishFuture() {
    setState(() {
      _dishFuture = food_authservice
          .fetchFilteredDishes(
            searchQuery: searchQuery,
            filterByMenuStatus: true,
          )
          .then((list) {
            _cachedDishes = list;
            return list;
          });
    });
  }

  // ─── App Bar ──────────────────────────────────────────────────────────────
  Widget _buildAppBar() {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 10.h),
      child: Row(
        children: [
          GestureDetector(
            onTap: _navigateBackToHome,
            child: Container(
              width: 38.r,
              height: 38.r,
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(10.r),
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(
                Icons.arrow_back_ios_rounded,
                color: AppColors.textPrimary,
                size: 16.sp,
              ),
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildVegChip(
                    label: 'Veg',
                    activeColor: AppColors.vegGreen,
                    isActive: _vegFilter == VegFilter.veg,
                    onTap: () {
                      setState(() {
                        _vegFilter = _vegFilter == VegFilter.veg
                            ? VegFilter.all
                            : VegFilter.veg;
                      });
                      _refreshDishFuture();
                    },
                  ),
                  SizedBox(width: 8.w),
                  _buildVegChip(
                    label: 'Non-Veg',
                    activeColor: AppColors.nonVegRed,
                    isActive: _vegFilter == VegFilter.nonVeg,
                    onTap: () {
                      setState(() {
                        _vegFilter = _vegFilter == VegFilter.nonVeg
                            ? VegFilter.all
                            : VegFilter.nonVeg;
                      });
                      _refreshDishFuture();
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVegChip({
    required String label,
    required Color activeColor,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: isActive ? activeColor : const Color(0xFFE66D33),
          borderRadius: BorderRadius.circular(20.r),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 13.sp,
          ),
        ),
      ),
    );
  }

  // ─── Cart Button ──────────────────────────────────────────────────────────
  Widget _buildCartButton() {
    if (_cartItemCount == 0) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
      child: GestureDetector(
        onTap: () async {
          final prefs = await SharedPreferences.getInstance();
          final vendorId = prefs.getInt('vendorId') ?? 0;
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TableCartScreen(
                vendorId: vendorId,
                bookingId: widget.bookingId,
                tableCode: widget.tableCode ?? '',
                seatingId: widget.bookingId,
                authToken: '',
                onPaymentSuccess: () => Navigator.pop(context),
                onBack: () => Navigator.pop(context),
              ),
            ),
          ).then((_) => _loadCartCount());
        },
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 14.h),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.accent, Color(0xFF7B3FA0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12.r),
            boxShadow: [
              BoxShadow(
                color: AppColors.accent.withOpacity(0.4),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.shopping_cart_rounded,
                color: Colors.white,
                size: 20,
              ),
              SizedBox(width: 8.w),
              Text(
                widget.tableCode != null && widget.tableCode!.isNotEmpty
                    ? 'Table ${widget.tableCode}  •  $_cartItemCount ${_cartItemCount == 1 ? 'item' : 'items'}'
                    : 'View Cart  •  $_cartItemCount ${_cartItemCount == 1 ? 'item' : 'items'}',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 15.sp,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        _navigateBackToHome();
        return false;
      },
      child: Theme(
        data: ThemeData.light().copyWith(
          scaffoldBackgroundColor: AppColors.bg,
          appBarTheme: const AppBarTheme(backgroundColor: AppColors.surface),
        ),
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: SafeArea(
            child: Column(
              children: [
                _buildAppBar(),
                Divider(color: AppColors.border, height: 1),
                Expanded(child: _buildScrollableFood()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScrollableFood() {
    return Column(
      children: [
        Expanded(
          child: NestedScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(),
            headerSliverBuilder: (context, innerBoxIsScrolled) => [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    _buildSearchBarWithOrderType(),
                    _buildHorizontalCategoriesStatic(),
                  ],
                ),
              ),
            ],
            body: FutureBuilder<List<Dish>>(
              future: _dishFuture,
              builder: (_, snapshot) => _buildDishListView(snapshot),
            ),
          ),
        ),
        _buildCartButton(),
      ],
    );
  }

  Widget _buildDishListView(AsyncSnapshot<List<Dish>> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }

    if (snapshot.hasError) {
      return _ErrorState(message: 'Error: ${snapshot.error}');
    }
    List<Dish> list = snapshot.data ?? [];

    // Only ENABLED root categories count. Dishes under a disabled category disappear.
    final enabledRootIds = _allCategories
        .where(_isCategoryEnabled)
        .map((d) => d.dishId)
        .whereType<int>()
        .toSet();

    // Only ENABLED subcategories of enabled categories
    final subIds = _menuItems
        .where((d) => enabledRootIds.contains(d.parentId) && _isEnabled(d))
        .map((d) => d.dishId)
        .whereType<int>()
        .toSet();

    // 1. Real dishes only: enabled, with an enabled subcategory parent
    list = list
        .where((d) => _isEnabled(d) && subIds.contains(d.parentId))
        .toList();

    // 2. Subcategory selected
    if (selectedSubCategoryDishId != null) {
      list = list
          .where((d) => d.parentId == selectedSubCategoryDishId)
          .toList();
    }
    // 3. Category selected -> dishes of its enabled subcategories
    else if (selectedCategoryDishId != null) {
      final subIdsOfCategory = _menuItems
          .where((d) => d.parentId == selectedCategoryDishId && _isEnabled(d))
          .map((d) => d.dishId)
          .whereType<int>()
          .toSet();
      list = list.where((d) => subIdsOfCategory.contains(d.parentId)).toList();
    }
    // 4. Nothing selected -> all remaining dishes

    // 5. Veg / Non-veg
    if (_vegFilter == VegFilter.veg) {
      list = list.where((d) => d.tag?.toLowerCase() == 'veg').toList();
    } else if (_vegFilter == VegFilter.nonVeg) {
      list = list.where((d) {
        final tag = d.tag?.toLowerCase();
        return tag == 'non_veg' || tag == 'non-veg' || tag == 'nonveg';
      }).toList();
    }

    if (list.isEmpty) {
      return const _EmptyState(
        icon: Icons.search_off_rounded,
        message: 'No dishes found',
      );
    }

    // Out-of-stock dishes go to the bottom but stay visible
    list.sort((a, b) {
      final aOut = _isOutOfStock(a);
      final bOut = _isOutOfStock(b);
      if (aOut == bOut) return 0;
      return aOut ? 1 : -1;
    });

    // ==========================================================
    // PRODUCT GRID
    // ==========================================================

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 16,
        mainAxisSpacing: 10,
        childAspectRatio: 0.68,
      ),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final dish = list[i];

        final img = dish.dishImage != null && dish.dishImage!.isNotEmpty
            ? Image.network(
                dish.dishImage!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.broken_image,
                  size: 40,
                  color: AppColors.textMuted,
                ),
              )
            : Icon(
                Icons.image_not_supported,
                size: 40,
                color: AppColors.textMuted,
              );

        return ProductCard(
          key: ValueKey('dish_${dish.dishId}'),
          imageWidget: img,
          name: dish.dishName ?? '',
          price: '₹${dish.price}',
          description: dish.description ?? '',
          effectivePrice: '₹${dish.effectivePrice}',
          cartButton: CartButton(
            key: ValueKey('cart_${dish.dishId}'),
            dishId: dish.dishId ?? 0,
            orderType: selectedOrderType,
            balanceQuantity: dish.balanceQuantity,
            onCartUpdated: _loadCartCount,
            bookingId: widget.bookingId,
            tableCode: widget.tableCode,
            vendorId: null,
            userId: widget.userId ?? 0,
          ),
          isOutOfStock:
              dish.stock?.toLowerCase() == 'out_of_stock' ||
              dish.balanceQuantity <= 0,
        );
      },
    );
  }

  Widget _buildHorizontalCategoriesStatic() {
    return FutureBuilder<List<Dish>>(
      future: _categoriesFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return SizedBox(
            height: 100.h,
            child: const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
          );
        }
        if (snap.hasError) {
          return SizedBox(
            height: 100.h,
            child: Center(
              child: Text(
                'Unable to load categories',
                style: TextStyle(fontSize: 12.sp, color: AppColors.textMuted),
              ),
            ),
          );
        }

        final all = snap.data ?? [];
        for (final d in all) {
          debugPrint(
            'RAW => ${d.dishName} parentId=${d.parentId} '
            'categoryId=${d.categoryId} menuStatus=${d.menuStatus}',
          );
        }

        final parents = all
            .where(
              (d) =>
                  (d.parentId ?? 0) == 0 &&
                  (d.categoryId ?? 0) == 0 &&
                  _isCategoryEnabled(d),
            )
            .toList();

        if (parents.isEmpty) return const SizedBox.shrink();

        List<Dish> subCategories = [];
        if (selectedCategoryDishId != null) {
          subCategories = _menuItems
              .where(
                (d) => d.parentId == selectedCategoryDishId && _isEnabled(d),
              )
              .toList();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Parent categories
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildCatChip(
                    index: 0,
                    name: 'All',
                    imageUrl: null,
                    isSelected: selectedCategoryDishId == null,
                    onTap: () {
                      setState(() {
                        selectedCategoryIndex = 0;
                        selectedCategoryDishId = null;
                        selectedCategoryId = null;
                        selectedSubCategoryDishId = null;
                        selectedSubCategoryId = null;
                      });

                      _refreshDishFuture();
                    },
                  ),

                  ...parents.asMap().entries.map((entry) {
                    final index = entry.key + 1;
                    final category = entry.value;

                    return _buildCatChip(
                      index: index,
                      name: category.dishName ?? '',
                      imageUrl: category.dishImage,
                      isSelected: selectedCategoryDishId == category.dishId,
                      onTap: () {
                        setState(() {
                          selectedCategoryIndex = index;
                          selectedCategoryDishId = category.dishId;
                          selectedCategoryId = category.categoryId;
                          selectedSubCategoryDishId = null;
                          selectedSubCategoryId = null;
                        });

                        _refreshDishFuture();
                      },
                    );
                  }),
                ],
              ),
            ),

            // Sub categories
            if (selectedCategoryDishId != null && subCategories.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 2.h),
                child: Wrap(
                  spacing: 6.w,
                  runSpacing: 6.h,
                  children: subCategories.map((sub) {
                    final isSelected = selectedSubCategoryDishId == sub.dishId;

                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          if (isSelected) {
                            selectedSubCategoryDishId = null;
                            selectedSubCategoryId = null;
                          } else {
                            selectedSubCategoryDishId = sub.dishId;
                            selectedSubCategoryId = sub.categoryId;
                          }
                        });

                        _refreshDishFuture();
                      },
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10.w,
                          vertical: 5.h,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.accent
                              : AppColors.surface,
                          borderRadius: BorderRadius.circular(5.r),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.accent
                                : AppColors.border,
                          ),
                        ),
                        child: Text(
                          sub.dishName ?? '',
                          style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? Colors.white
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

            Divider(height: 1, color: AppColors.border),
          ],
        );
      },
    );
  }

  Widget _buildCatChip({
    required int index,
    required String name,
    String? imageUrl,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 66.w,
        margin: EdgeInsets.only(right: 10.w),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 52.r,
              height: 52.r,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? AppColors.accentLight : AppColors.bg,
                border: Border.all(
                  color: isSelected ? AppColors.accent : AppColors.border,
                  width: isSelected ? 2 : 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppColors.accent.withOpacity(0.2),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
              child: Center(child: _catImage(imageUrl)),
            ),
            SizedBox(height: 5.h),
            Text(
              name,
              style: TextStyle(
                fontSize: 9.sp,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? AppColors.accent : AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _catImage(String? url) {
    if (url == null || url.isEmpty) {
      return Icon(
        Icons.category_rounded,
        size: 22.r,
        color: AppColors.textMuted,
      );
    }
    if (url.startsWith('http')) {
      return ClipOval(
        child: Image.network(
          url,
          width: 44.r,
          height: 44.r,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(
            Icons.category_rounded,
            size: 22.r,
            color: AppColors.textMuted,
          ),
        ),
      );
    }
    return ClipOval(
      child: Image.memory(
        base64Decode(url),
        width: 44.r,
        height: 44.r,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Icon(
          Icons.category_rounded,
          size: 22.r,
          color: AppColors.textMuted,
        ),
      ),
    );
  }

  Widget _buildSearchBarWithOrderType() {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: AppColors.border),
              ),
              child: TextField(
                controller: searchController,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 14.sp),
                decoration: InputDecoration(
                  hintText: 'Search dishes…',
                  hintStyle: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 14.sp,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: AppColors.textMuted,
                    size: 20.sp,
                  ),
                  suffixIcon: searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            color: AppColors.textMuted,
                            size: 18.sp,
                          ),
                          onPressed: () => searchController.clear(),
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 12.h,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Container(
            decoration: BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(12.r),
              border: Border.all(color: AppColors.border),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? subtitle;
  const _EmptyState({required this.icon, required this.message, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.accentLight,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(icon, color: AppColors.accent, size: 32),
          ),
          const SizedBox(height: 14),
          Text(
            message,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 5),
            Text(
              subtitle!,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  const _ErrorState({required this.message});
  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      message,
      style: const TextStyle(color: AppColors.accentRed, fontSize: 14),
    ),
  );
}

// ─── Product Card ─────────────────────────────────────────────────────────────
class ProductCard extends StatelessWidget {
  final Widget imageWidget;
  final String name;
  final String price;
  final String description;
  final String effectivePrice;
  final Widget cartButton;
  final bool isOutOfStock;

  const ProductCard({
    super.key,
    required this.imageWidget,
    required this.name,
    required this.price,
    required this.description,
    required this.effectivePrice,
    required this.cartButton,
    required this.isOutOfStock,
  });

  @override
  Widget build(BuildContext context) {
    final orig = double.tryParse(price.replaceAll('₹', '')) ?? 0;
    final eff = double.tryParse(effectivePrice.replaceAll('₹', '')) ?? 0;
    final hasDiscount = eff < orig;

    return AbsorbPointer(
      absorbing: isOutOfStock,
      child: Opacity(
        opacity: isOutOfStock ? 0.55 : 1.0,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadowMd,
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(14),
                    ),
                    child: SizedBox(
                      height: 100,
                      width: double.infinity,
                      child: imageWidget,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Text(
                          hasDiscount ? effectivePrice : price,
                          style: TextStyle(
                            color: hasDiscount
                                ? AppColors.accentGreen
                                : AppColors.accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        if (hasDiscount) ...[
                          const SizedBox(width: 4),
                          Text(
                            price,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              decoration: TextDecoration.lineThrough,
                              decorationColor: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                    child: Center(child: cartButton),
                  ),
                ],
              ),
              if (isOutOfStock)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentRed,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Out of Stock',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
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

// ─── Cart Button ──────────────────────────────────────────────────────────────
class CartButton extends StatefulWidget {
  final int dishId;
  final OrderType orderType;
  final int balanceQuantity;
  final Function()? onCartUpdated;
  final int? bookingId;
  final String? tableCode;
  final int? vendorId;
  final int userId;

  const CartButton({
    super.key,
    required this.dishId,
    required this.orderType,
    required this.balanceQuantity,
    this.onCartUpdated,
    this.bookingId,
    this.tableCode,
    this.vendorId,
    required this.userId,
  });

  @override
  State<CartButton> createState() => _CartButtonState();
}

class _CartButtonState extends State<CartButton> {
  int itemCount = 0;
  bool _isLoading = false;
  bool _isOutOfStock = false;
  int? _cartItemId;
  int? _cartId;
  bool _isUpdating = false;

  @override
  void initState() {
    super.initState();
    _isOutOfStock = widget.balanceQuantity <= 0;
    _loadQty();
    Utils.itemCount.addListener(_onCartChanged);
  }

  @override
  void didUpdateWidget(CartButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dishId != widget.dishId) _loadQty();
  }

  @override
  void dispose() {
    Utils.itemCount.removeListener(_onCartChanged);
    super.dispose();
  }

  void _onCartChanged() {
    if (mounted && !_isUpdating) _loadQty(showLoading: false);
  }

  // ── Get vendorId helper ───────────────────────────────────────────────────
  Future<int> _getVendorId() async {
    int vendorId = widget.vendorId ?? 0;
    if (vendorId == 0) {
      final prefs = await SharedPreferences.getInstance();
      vendorId = prefs.getInt('vendorId') ?? 0;
    }
    return vendorId;
  }

  // ── Load qty from server ──────────────────────────────────────────────────
  Future<void> _loadQty({bool showLoading = true}) async {
    if (_isUpdating) return;
    if (showLoading && mounted) setState(() => _isLoading = true);

    try {
      final vendorId = await _getVendorId();

      final cart = await DineoutAuthService.fetchCartByBooking(
        vendorId: vendorId,
        bookingId: widget.bookingId ?? 0,
      );

      if (!mounted) return;

      if (cart != null) {
        _cartId = cart.cartId;

        final matching = cart.cartItems
            .where((i) => i.dishId == widget.dishId)
            .toList();

        if (matching.isEmpty) {
          setState(() {
            itemCount = 0;
            _cartItemId = null;
          });
        } else {
          final totalQty = matching.fold(
            0,
            (sum, i) => sum + i.quantity,
          ); // ← fix
          final latestItem = matching.last;
          setState(() {
            itemCount = totalQty;
            _cartItemId = latestItem.itemId;
          });
        }
      } else {
        setState(() {
          itemCount = 0;
          _cartItemId = null;
          _cartId = null;
        });
      }
    } catch (e) {
      // debugPrint('Error loading qty: $e');
      if (mounted) {
        setState(() {
          itemCount = 0;
          _cartItemId = null;
          _cartId = null;
        });
      }
    } finally {
      if (showLoading && mounted) setState(() => _isLoading = false);
    }
  }

  // ── Add to cart ───────────────────────────────────────────────────────────
  Future<void> _addToCart() async {
    if (_isOutOfStock || _isUpdating) return;

    setState(() => _isLoading = true);
    _isUpdating = true;

    try {
      final int seatingId = widget.bookingId ?? 0;

      final cartData = await DineoutAuthService.addToCartByTable(
        vendorId: await _getVendorId(),
        bookingId: widget.bookingId ?? 0,
        tableCode: widget.tableCode ?? '',
        items: [
          {"dishId": widget.dishId, "quantity": 1},
        ],
        userId: widget.userId,
      );
      // debugPrint('🛒 cartData response: $cartData');

      if (cartData != null && mounted) {
        // ✅ FIX: Parse cartItems correctly
        final List<dynamic> cartItems = cartData['cartItems'] ?? [];

        // Calculate total items in cart
        int totalItems = 0;
        int dishItemCount = 0;
        int? newItemId;

        for (var item in cartItems) {
          totalItems += (item['quantity'] as int? ?? 0);

          if (item['dishId'] == widget.dishId) {
            dishItemCount += (item['quantity'] as int? ?? 0);
            newItemId = item['itemId'] as int?;
          }
        }

        setState(() {
          itemCount = dishItemCount;
          if (newItemId != null) {
            _cartItemId = newItemId;
          }
        });

        Utils.itemCount.value = totalItems;
        widget.onCartUpdated?.call();
      }
    } catch (e) {
      // debugPrint('💥 Error adding to cart: $e');
    } finally {
      _isUpdating = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Remove from cart ──────────────────────────────────────────────────────
  Future<void> _removeFromCart() async {
    if (_cartItemId == null || _cartId == null) return;

    setState(() => _isLoading = true);
    _isUpdating = true;

    try {
      final vendorId = await _getVendorId();
      final int bookingId = widget.bookingId ?? 0;

      final ok = await DineoutAuthService.removeCartItem(
        itemId: _cartItemId!,
        vendorId: vendorId,
        bookingId: bookingId,
      );

      if (ok && mounted) {
        final newCount = itemCount - 1;
        setState(() {
          itemCount = newCount;
          if (newCount == 0) _cartItemId = null;
        });

        Utils.itemCount.value = (Utils.itemCount.value - 1).clamp(0, 999);
        widget.onCartUpdated?.call();

        if (newCount > 0) await _loadQty(showLoading: false);
      } else {
        await _loadQty(showLoading: false);
      }
    } catch (e) {
      // debugPrint('💥 Error removing cart item: $e');
      await _loadQty(showLoading: false);
    } finally {
      _isUpdating = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: AppColors.accent,
        ),
      );
    }

    if (itemCount == 0) {
      return GestureDetector(
        onTap: _isOutOfStock || _isUpdating ? null : _addToCart,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: _isOutOfStock ? AppColors.bg : AppColors.accentLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _isOutOfStock
                  ? AppColors.border
                  : AppColors.accent.withOpacity(0.4),
            ),
          ),
          child: Center(
            child: Text(
              _isOutOfStock ? 'Out of Stock' : '+ Add',
              style: TextStyle(
                color: _isOutOfStock ? AppColors.textMuted : AppColors.accent,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            icon: const Icon(Icons.remove, color: Colors.white, size: 16),
            onPressed: _isUpdating ? null : _removeFromCart,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
          Text(
            '$itemCount',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add, color: Colors.white, size: 16),
            onPressed: _isUpdating
                ? null
                : () {
                    if (itemCount < widget.balanceQuantity ||
                        widget.balanceQuantity == -1) {
                      _addToCart();
                    }
                  },
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }
}
