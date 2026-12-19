class HdlBranch {
  final String id;
  final String name;
  final String city;
  final String defaultAddress;

  const HdlBranch({
    required this.id,
    required this.name,
    required this.city,
    required this.defaultAddress,
  });
}

class HdlBranches {
  static const List<HdlBranch> list = [
    HdlBranch(
      id: 'gi',
      name: 'Grand Indonesia',
      city: 'Jakarta Pusat',
      defaultAddress: 'Grand Indonesia West Mall Lt. 3A, Jl. M.H. Thamrin No.1',
    ),
    HdlBranch(
      id: 'mta',
      name: 'Mall Taman Anggrek',
      city: 'Jakarta Barat',
      defaultAddress: 'Mall Taman Anggrek Lt. 1, Jl. Letjen S. Parman',
    ),
    HdlBranch(
      id: 'pik',
      name: 'PIK Avenue',
      city: 'Jakarta Utara',
      defaultAddress: 'PIK Avenue Lt. 1, Pantai Indah Kapuk',
    ),
    HdlBranch(
      id: 'gancit',
      name: 'Gandaria City',
      city: 'Jakarta Selatan',
      defaultAddress: 'Gandaria City Mall Lt. UG, Jl. Sultan Iskandar Muda',
    ),
    HdlBranch(
      id: 'mkg',
      name: 'Mall Kelapa Gading 3',
      city: 'Jakarta Utara',
      defaultAddress: 'Mall Kelapa Gading 3 Lt. Ground',
    ),
    HdlBranch(
      id: 'pakuwon',
      name: 'Pakuwon Mall',
      city: 'Surabaya',
      defaultAddress: 'Pakuwon Mall Lt. Ground, Surabaya',
    ),
    HdlBranch(
      id: 'custom',
      name: 'Cabang Restoran',
      city: 'Indonesia',
      defaultAddress: 'Store Outlet',
    ),
  ];
}
