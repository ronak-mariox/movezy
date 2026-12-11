import React, { useState, useEffect, useCallback } from "react";
import {
  Plus,
  Edit2,
  Trash2,
  X,
  Save,
  Filter,
  RotateCcw,
  ToggleLeft,
  ToggleRight,
  CheckCircle,
  AlertCircle,
  Loader2,
  Package,
  Star,
  Upload,
} from "lucide-react";
import {
  fetchGoodsTypes,
  createGoodsType,
  updateGoodsType,
  toggleGoodsType,
  deleteGoodsType,
  fetchVehicleTypes,
  type GoodsTypeItem,
  type VehicleTypeItem,
} from "../services/api";
import { type PageSize } from "../hooks/usePagination";
import Pagination from "../components/Pagination";
import { useDialog } from "../components/Layout/Dialog";

interface FormData {
  name: string;
  code: string;
  category: "BUSINESS" | "PERSONAL";
  description: string;
  icon: string;
  allowedVehicleTypes: string[];
  sortOrder: number | string;
}

const initialFormData: FormData = {
  name: "",
  code: "",
  category: "PERSONAL",
  description: "",
  icon: "",
  allowedVehicleTypes: [],
  sortOrder: 0,
};

/** An icon value is either an image URL (uploaded or pasted) or an emoji. */
const isImageIcon = (icon?: string) => !!icon && /^(https?:|blob:|data:image\/)/i.test(icon.trim());

/** Category icon: the image when it is a URL, otherwise the emoji (default box). */
const CategoryIcon: React.FC<{ icon?: string; className?: string }> = ({ icon, className }) => {
  const [failed, setFailed] = useState(false);
  useEffect(() => setFailed(false), [icon]);
  if (isImageIcon(icon) && !failed) {
    return (
      <img
        src={icon}
        alt=""
        className={className || "object-cover w-full h-full rounded-lg"}
        onError={() => setFailed(true)}
      />
    );
  }
  return <span>{icon && !isImageIcon(icon) ? icon : "📦"}</span>;
};

const CategoryManagement: React.FC = () => {
  const dialog = useDialog();
  const [categories, setCategories] = useState<GoodsTypeItem[]>([]);
  const [vehicleTypes, setVehicleTypes] = useState<VehicleTypeItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [actionLoading, setActionLoading] = useState<string | null>(null);

  const [isModalOpen, setIsModalOpen] = useState(false);
  const [isEditing, setIsEditing] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [formData, setFormData] = useState<FormData>(initialFormData);
  // Icon image chosen for upload (like Vehicle Image on vehicle types).
  const [iconFile, setIconFile] = useState<File | null>(null);
  const [iconPreview, setIconPreview] = useState<string | null>(null);

  const [filterStatus, setFilterStatus] = useState<"all" | "active" | "inactive">("all");
  const [notification, setNotification] = useState<{ type: "success" | "error"; message: string } | null>(null);

  // Server-side pagination state
  const [page, setPage] = useState(1);
  const [limit, setLimit] = useState<PageSize>(10);
  const [paginationMeta, setPaginationMeta] = useState({ total: 0, pages: 0 });

  const showNotification = (type: "success" | "error", message: string) => {
    setNotification({ type, message });
    setTimeout(() => setNotification(null), 4000);
  };

  const loadData = useCallback(async (p: number, l: number) => {
    try {
      setLoading(true);
      const [catRes, vtRes] = await Promise.all([
        fetchGoodsTypes({
          page: p,
          limit: l,
          status: filterStatus !== "all" ? filterStatus : undefined,
        }),
        fetchVehicleTypes(),
      ]);
      setCategories(catRes.data?.goodsTypes || catRes.goodsTypes || []);
      if (catRes.data?.pagination) {
        setPaginationMeta({
          total: catRes.data.pagination.total || 0,
          pages: catRes.data.pagination.pages || 0,
        });
      }
      setVehicleTypes(vtRes.data?.vehicleTypes || vtRes.vehicleTypes || []);
    } catch (error: unknown) {
      showNotification("error", error instanceof Error ? error.message : "Failed to load data");
    } finally {
      setLoading(false);
    }
  }, [filterStatus]);

  const prevFilterRef = React.useRef(filterStatus);
  useEffect(() => {
    const filterChanged = prevFilterRef.current !== filterStatus;
    prevFilterRef.current = filterStatus;
    if (filterChanged && page !== 1) {
      setPage(1);
    } else {
      loadData(page, limit);
    }
  }, [page, limit, filterStatus, loadData]);

  const resetIconPicker = () => {
    setIconFile(null);
    setIconPreview(null);
  };

  const handleAdd = () => {
    resetIconPicker();
    setFormData(initialFormData);
    setIsEditing(false);
    setEditingId(null);
    setIsModalOpen(true);
  };

  const handleEdit = (cat: GoodsTypeItem) => {
    resetIconPicker();
    setFormData({
      name: cat.name,
      code: cat.code,
      category: cat.category,
      description: cat.description || "",
      icon: cat.icon || "",
      allowedVehicleTypes: cat.allowedVehicleTypes?.map((v) => v._id) || [],
      sortOrder: cat.sortOrder || 0,
    });
    setIsEditing(true);
    setEditingId(cat._id);
    setIsModalOpen(true);
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    try {
      setActionLoading("submit");
      const payload = { ...formData, sortOrder: Number(formData.sortOrder) || 0 };
      if (isEditing && editingId) {
        await updateGoodsType(editingId, payload as any, iconFile || undefined);
        showNotification("success", "Category updated successfully");
      } else {
        await createGoodsType(payload as any, iconFile || undefined);
        showNotification("success", "Category created successfully");
      }
      setIsModalOpen(false);
      resetIconPicker();
      loadData(page, limit);
    } catch (error: unknown) {
      showNotification("error", error instanceof Error ? error.message : "Failed to save category");
    } finally {
      setActionLoading(null);
    }
  };

  const handleToggle = async (id: string) => {
    try {
      setActionLoading(id);
      await toggleGoodsType(id);
      loadData(page, limit);
      showNotification("success", "Status updated");
    } catch (error: unknown) {
      showNotification("error", error instanceof Error ? error.message : "Failed to toggle");
    } finally {
      setActionLoading(null);
    }
  };

  const handleDelete = async (id: string) => {
    const ok = await dialog.confirm({ title: "Delete category?", message: "This category will be permanently removed.", tone: "danger", confirmLabel: "Delete" });
    if (!ok) return;
    try {
      setActionLoading(id);
      await deleteGoodsType(id);
      loadData(page, limit);
      showNotification("success", "Category deleted");
    } catch (error: unknown) {
      showNotification("error", error instanceof Error ? error.message : "Failed to delete");
    } finally {
      setActionLoading(null);
    }
  };

  const handleVehicleToggle = (vtId: string) => {
    setFormData((prev) => ({
      ...prev,
      allowedVehicleTypes: prev.allowedVehicleTypes.includes(vtId)
        ? prev.allowedVehicleTypes.filter((id) => id !== vtId)
        : [...prev.allowedVehicleTypes, vtId],
    }));
  };

  const totalCategories = paginationMeta.total;
  const activeCategories = categories.filter((c) => c.isActive && !c.isDeleted).length;

  // From the list endpoint's booking aggregation. goodsTypeId is recorded on
  // bookings only from the field's introduction, so these figures start there
  // — the captions say "since tracking began" rather than implying all-time.
  const mostUsed = categories.reduce<GoodsTypeItem | null>(
    (best, c) =>
      (c.usage?.orders ?? 0) > (best?.usage?.orders ?? 0) ? c : best,
    null,
  );
  const categoriesRevenue = categories.reduce(
    (sum, c) => sum + (c.usage?.completedRevenue ?? 0),
    0,
  );
  // Real breakdown by the category field (no per-category booking analytics exist).
  const businessCategories = categories.filter((c) => c.category === "BUSINESS").length;
  const personalCategories = categories.filter((c) => c.category === "PERSONAL").length;

  // Server-side: data is already filtered and paginated
  const paginatedCategories = categories;
  const totalItems = paginationMeta.total;
  const totalPages = paginationMeta.pages;
  const startIndex = totalItems === 0 ? 0 : (page - 1) * limit + 1;
  const endIndex = Math.min(page * limit, totalItems);

  return (
    <div className="min-h-screen p-6 bg-gray-50">
      {notification && (
        <div className={`fixed top-4 right-4 z-50 flex items-center gap-2 px-4 py-3 rounded-lg shadow-lg ${notification.type === "success" ? "bg-green-500 text-white" : "bg-red-500 text-white"}`}>
          {notification.type === "success" ? <CheckCircle className="w-5 h-5" /> : <AlertCircle className="w-5 h-5" />}
          <span>{notification.message}</span>
        </div>
      )}

      {/* Header */}
      <div className="flex items-center justify-between mb-6">
        <div>
          <h1 className="text-2xl font-bold text-gray-800">Delivery Categories</h1>
          <p className="mt-1 text-gray-600">Manage goods categories that customers see during booking.</p>
        </div>
        <button onClick={handleAdd} className="flex items-center gap-2 px-4 py-2 text-white bg-blue-600 rounded-lg hover:bg-blue-700">
          <Plus className="w-4 h-4" /> Add Category
        </button>
      </div>

      {/* KPI Strip */}
      <div className="grid grid-cols-2 gap-4 mb-6 md:grid-cols-5">
        <div className="p-5 bg-white border border-gray-100 border-l-4 !border-l-blue-500 shadow-sm rounded-2xl">
          <div className="flex items-center justify-between">
            <div>
              <p className="text-xs font-medium text-gray-500 uppercase">Total Categories</p>
              <h3 className="mt-1 text-2xl font-bold text-gray-800">{totalCategories}</h3>
              <p className="mt-1 text-xs text-blue-600">{activeCategories} active</p>
            </div>
            <div className="flex items-center justify-center bg-blue-50 w-11 h-11 rounded-xl">
              <Package className="w-5 h-5 text-blue-600" />
            </div>
          </div>
        </div>

        <div className="p-5 bg-white border border-gray-100 border-l-4 !border-l-green-500 shadow-sm rounded-2xl">
          <div className="flex items-center justify-between">
            <div>
              <p className="text-xs font-medium text-gray-500 uppercase">Most Used</p>
              <h3 className="mt-1 text-lg font-bold text-gray-800 truncate max-w-[140px]">
                {mostUsed && (mostUsed.usage?.orders ?? 0) > 0 ? mostUsed.name : "—"}
              </h3>
              <p className="mt-1 text-xs text-green-600">
                {mostUsed && (mostUsed.usage?.orders ?? 0) > 0
                  ? `${mostUsed.usage!.orders} orders since tracking began`
                  : "No tracked orders yet"}
              </p>
            </div>
            <div className="flex items-center justify-center bg-green-50 w-11 h-11 rounded-xl">
              <CheckCircle className="w-5 h-5 text-green-600" />
            </div>
          </div>
        </div>

        <div className="p-5 bg-white border border-gray-100 border-l-4 !border-l-emerald-500 shadow-sm rounded-2xl">
          <div className="flex items-center justify-between">
            <div>
              <p className="text-xs font-medium text-gray-500 uppercase">Revenue Contribution</p>
              <h3 className="mt-1 text-2xl font-bold text-gray-800">
                ₹{categoriesRevenue.toLocaleString("en-IN")}
              </h3>
              <p className="mt-1 text-xs text-gray-500">Completed · since tracking began</p>
            </div>
            <div className="flex items-center justify-center bg-emerald-50 w-11 h-11 rounded-xl">
              <Package className="w-5 h-5 text-emerald-600" />
            </div>
          </div>
        </div>

        <div className="p-5 bg-white border border-gray-100 border-l-4 !border-l-amber-500 shadow-sm rounded-2xl">
          <div className="flex items-center justify-between">
            <div>
              <p className="text-xs font-medium text-gray-500 uppercase">Business</p>
              <h3 className="mt-1 text-2xl font-bold text-gray-800">{businessCategories}</h3>
              <p className="mt-1 text-xs text-amber-600">Business categories (this page)</p>
            </div>
            <div className="flex items-center justify-center bg-amber-50 w-11 h-11 rounded-xl">
              <Star className="w-5 h-5 text-amber-600" />
            </div>
          </div>
        </div>

        <div className="p-5 bg-white border border-gray-100 border-l-4 !border-l-purple-500 shadow-sm rounded-2xl">
          <div className="flex items-center justify-between">
            <div>
              <p className="text-xs font-medium text-gray-500 uppercase">Personal</p>
              <h3 className="mt-1 text-2xl font-bold text-gray-800">{personalCategories}</h3>
              <p className="mt-1 text-xs text-purple-600">Personal categories (this page)</p>
            </div>
            <div className="flex items-center justify-center bg-purple-50 w-11 h-11 rounded-xl">
              <Package className="w-5 h-5 text-purple-600" />
            </div>
          </div>
        </div>
      </div>

      {/* Filters */}
      <div className="flex items-center gap-4 p-4 mb-6 bg-white border border-gray-100 shadow-sm rounded-xl">
        <div className="relative flex-1 max-w-xs">
          <select className="w-full px-3 py-2 bg-white border border-gray-200 rounded-lg appearance-none focus:outline-none focus:ring-2 focus:ring-blue-500" value={filterStatus} onChange={(e) => setFilterStatus(e.target.value as any)}>
            <option value="all">All Status</option>
            <option value="active">Active</option>
            <option value="inactive">Inactive</option>
          </select>
          <Filter className="absolute w-4 h-4 text-gray-400 -translate-y-1/2 pointer-events-none right-3 top-1/2" />
        </div>
        <button onClick={() => loadData(page, limit)} className="flex items-center gap-2 px-4 py-2 text-gray-700 bg-gray-100 rounded-lg hover:bg-gray-200">
          <RotateCcw className="w-4 h-4" /> Refresh
        </button>
      </div>

      {/* Loading / Grid */}
      {loading ? (
        <div className="flex items-center justify-center py-20"><Loader2 className="w-8 h-8 text-blue-600 animate-spin" /></div>
      ) : (
        <>
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-3">
          {paginatedCategories.map((cat) => {
            return (
            <div key={cat._id} className={`bg-white rounded-xl shadow-sm border overflow-hidden hover:shadow-md transition-all ${cat.isActive ? "border-gray-100" : "border-yellow-200 bg-yellow-50"}`}>
              {/* Card Header */}
              <div className="p-4 border-b border-gray-100">
                <div className="flex items-start justify-between">
                  <div className="flex items-center gap-3">
                    <div className="flex items-center justify-center w-12 h-12 overflow-hidden text-2xl bg-blue-100 rounded-lg">
                      <CategoryIcon icon={cat.icon} />
                    </div>
                    <div>
                      <h3 className="font-semibold text-gray-900">{cat.name}</h3>
                      <p className="text-xs text-gray-500">{cat.code} · {cat.category}</p>
                    </div>
                  </div>
                  <span className={`px-2 py-1 text-xs font-medium rounded-full ${cat.isActive ? "text-green-700 bg-green-100" : "text-yellow-700 bg-yellow-100"}`}>
                    {cat.isActive ? "Active" : "Inactive"}
                  </span>
                </div>
              </div>
              {/* Card Body */}
              <div className="p-4 space-y-3">
                {cat.description && <p className="text-sm text-gray-600 line-clamp-2">{cat.description}</p>}
                {cat.usage && (
                  <div className="grid grid-cols-3 gap-2 text-center">
                    <div className="bg-gray-50 rounded-lg py-1.5">
                      <p className="text-[10px] uppercase text-gray-400">Orders</p>
                      <p className="text-sm font-bold text-gray-800">{cat.usage.orders}</p>
                    </div>
                    <div className="bg-gray-50 rounded-lg py-1.5">
                      <p className="text-[10px] uppercase text-gray-400">Revenue</p>
                      <p className="text-sm font-bold text-gray-800">
                        ₹{cat.usage.completedRevenue.toLocaleString("en-IN")}
                      </p>
                    </div>
                    <div className="bg-gray-50 rounded-lg py-1.5" title="Average value of completed orders">
                      <p className="text-[10px] uppercase text-gray-400">AOV</p>
                      <p className="text-sm font-bold text-gray-800">
                        {cat.usage.avgOrderValue != null
                          ? `₹${cat.usage.avgOrderValue.toLocaleString("en-IN")}`
                          : "—"}
                      </p>
                    </div>
                  </div>
                )}

                <div className="flex items-center justify-between p-3 bg-gray-50 rounded-lg">
                  <div>
                    <p className="text-[10px] font-semibold text-gray-400 uppercase">Type</p>
                    <p className="text-sm font-medium text-gray-800">{cat.category}</p>
                  </div>
                  <div className="text-right">
                    <p className="text-[10px] font-semibold text-gray-400 uppercase">Sort Order</p>
                    <p className="text-sm font-medium text-gray-800">#{cat.sortOrder}</p>
                  </div>
                </div>

                <div>
                  <span className="text-xs text-gray-500">Recommended vehicles</span>
                  <div className="flex flex-wrap gap-1 mt-1">
                    {cat.allowedVehicleTypes && cat.allowedVehicleTypes.length > 0 ? (
                      cat.allowedVehicleTypes.map((vt) => (
                        <span key={vt._id} className="px-2 py-0.5 bg-blue-100 text-blue-700 text-xs rounded-full">{vt.name}</span>
                      ))
                    ) : (
                      <span className="px-2 py-0.5 bg-gray-100 text-gray-500 text-xs rounded-full">All vehicles</span>
                    )}
                  </div>
                </div>
              </div>
              {/* Card Footer */}
              <div className="flex items-center justify-end gap-2 px-4 py-3 border-t border-gray-100 bg-gray-50">
                {actionLoading === cat._id ? (
                  <Loader2 className="w-5 h-5 text-gray-400 animate-spin" />
                ) : (
                  <>
                    <button onClick={() => handleToggle(cat._id)} className={`p-2 rounded-lg transition-colors ${cat.isActive ? "text-green-600 bg-green-100 hover:bg-green-200" : "text-gray-400 bg-gray-100 hover:bg-gray-200"}`} title={cat.isActive ? "Deactivate" : "Activate"}>
                      {cat.isActive ? <ToggleRight className="w-5 h-5" /> : <ToggleLeft className="w-5 h-5" />}
                    </button>
                    <button onClick={() => handleEdit(cat)} className="p-2 text-blue-600 bg-blue-100 rounded-lg hover:bg-blue-200" title="Edit"><Edit2 className="w-4 h-4" /></button>
                    <button onClick={() => handleDelete(cat._id)} className="p-2 text-red-600 bg-red-100 rounded-lg hover:bg-red-200" title="Delete"><Trash2 className="w-4 h-4" /></button>
                  </>
                )}
              </div>
            </div>
            );
          })}
        </div>
        <Pagination
          currentPage={page}
          totalPages={totalPages}
          onPageChange={setPage}
          totalItems={totalItems}
          startIndex={startIndex}
          endIndex={endIndex}
          itemLabel="categories"
          pageSize={limit}
          onPageSizeChange={(size) => { setLimit(size as PageSize); setPage(1); }}
        />
        </>)}

      {/* Empty */}
      {!loading && paginatedCategories.length === 0 && (
        <div className="py-16 text-center">
          <Package className="w-16 h-16 mx-auto mb-4 text-gray-300" />
          <h3 className="text-lg font-medium text-gray-900">No categories found</h3>
          <p className="mt-1 text-gray-500">Add your first delivery category to get started.</p>
          <button onClick={handleAdd} className="inline-flex items-center gap-2 px-4 py-2 mt-4 text-white bg-blue-600 rounded-lg hover:bg-blue-700">
            <Plus className="w-4 h-4" /> Add Category
          </button>
        </div>
      )}

      {/* Modal */}
      {isModalOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black bg-opacity-50">
          <div className="flex flex-col w-full max-w-2xl overflow-hidden bg-white shadow-xl rounded-xl max-h-[90vh]">
            <div className="flex items-center justify-between p-6 border-b border-gray-100">
              <h2 className="text-xl font-bold text-gray-800">{isEditing ? "Edit Category" : "Add New Category"}</h2>
              <button onClick={() => setIsModalOpen(false)} className="text-gray-400 hover:text-gray-600"><X className="w-5 h-5" /></button>
            </div>

            <form onSubmit={handleSubmit} className="flex-1 p-6 space-y-4 overflow-y-auto">
              {/* Name & Code */}
              <div className="grid grid-cols-2 gap-4">
                <div>
                  <label className="block mb-1 text-sm font-medium text-gray-700">Name *</label>
                  <input type="text" required value={formData.name} onChange={(e) => setFormData({ ...formData, name: e.target.value })} className="w-full px-4 py-2 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500" placeholder="e.g. Furniture" />
                </div>
                <div>
                  <label className="block mb-1 text-sm font-medium text-gray-700">Code *</label>
                  <input type="text" required value={formData.code} onChange={(e) => setFormData({ ...formData, code: e.target.value.toUpperCase() })} className="w-full px-4 py-2 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500" placeholder="e.g. FURNITURE" />
                </div>
              </div>

              {/* Category & Sort */}
              <div className="grid grid-cols-2 gap-4">
                <div>
                  <label className="block mb-1 text-sm font-medium text-gray-700">Category Type</label>
                  <select value={formData.category} onChange={(e) => setFormData({ ...formData, category: e.target.value as any })} className="w-full px-4 py-2 bg-white border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500">
                    <option value="PERSONAL">Personal</option>
                    <option value="BUSINESS">Business</option>
                  </select>
                </div>
                <div>
                  <label className="block mb-1 text-sm font-medium text-gray-700">Sort Order</label>
                  <input type="number" min="0" value={formData.sortOrder} onChange={(e) => setFormData({ ...formData, sortOrder: e.target.value === '' ? '' : Number(e.target.value) })} className="w-full px-4 py-2 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500" />
                </div>
              </div>

              {/* Description */}
              <div>
                <label className="block mb-1 text-sm font-medium text-gray-700">Description</label>
                <input type="text" value={formData.description} onChange={(e) => setFormData({ ...formData, description: e.target.value })} className="w-full px-4 py-2 border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500" placeholder="Short description" />
              </div>

              {/* Icon: upload an image (like Vehicle Image), or type an emoji / URL */}
              <div>
                <label className="block mb-1 text-sm font-medium text-gray-700">Category Icon</label>
                <div className="flex items-center gap-4">
                  <div className="flex items-center justify-center w-16 h-16 overflow-hidden text-3xl border rounded-lg bg-gray-50">
                    <CategoryIcon icon={iconPreview || formData.icon} className="object-cover w-16 h-16" />
                  </div>
                  <label className="flex items-center gap-2 px-4 py-2 text-sm text-blue-600 border border-blue-300 rounded-lg cursor-pointer hover:bg-blue-50">
                    <Upload className="w-4 h-4" />
                    {iconFile ? iconFile.name : "Upload Icon"}
                    <input
                      type="file"
                      accept="image/*"
                      className="hidden"
                      onChange={(e) => {
                        const file = e.target.files?.[0];
                        if (file) {
                          setIconFile(file);
                          setIconPreview(URL.createObjectURL(file));
                        }
                        e.target.value = "";
                      }}
                    />
                  </label>
                  {(iconFile || formData.icon) && (
                    <button
                      type="button"
                      onClick={() => { resetIconPicker(); setFormData({ ...formData, icon: "" }); }}
                      className="text-sm text-red-600 hover:underline"
                    >
                      Remove
                    </button>
                  )}
                </div>
                <input
                  type="text"
                  value={iconFile ? "" : formData.icon}
                  disabled={!!iconFile}
                  onChange={(e) => setFormData({ ...formData, icon: e.target.value })}
                  className="w-full px-4 py-2 mt-2 text-sm border border-gray-200 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-500 disabled:bg-gray-50"
                  placeholder={iconFile ? "Uploaded image will be used" : "Or type an emoji / image URL"}
                />
                <p className="mt-1 text-xs text-gray-500">PNG / JPG / WebP, square works best. Customers see this when they pick a delivery category.</p>
              </div>

              {/* Allowed Vehicle Types */}
              <div className="pt-4 border-t border-gray-100">
                <h3 className="mb-3 text-sm font-semibold text-gray-700">Recommended vehicles</h3>
                <p className="mb-2 text-xs text-gray-500">Ranked first for this category; every vehicle stays available to the customer. Leave empty for no preference.</p>
                <div className="grid grid-cols-2 gap-2">
                  {vehicleTypes.filter((vt) => !vt.isDeleted && vt.isActive).map((vt) => (
                    <label key={vt._id} className="flex items-center gap-2 p-2 border border-gray-200 rounded-lg cursor-pointer hover:bg-blue-50">
                      <input type="checkbox" checked={formData.allowedVehicleTypes.includes(vt._id)} onChange={() => handleVehicleToggle(vt._id)} className="w-4 h-4 text-blue-600 border-gray-300 rounded focus:ring-blue-500" />
                      <span className="text-sm text-gray-700">{vt.name}</span>
                      <span className="ml-auto text-xs text-gray-400">{vt.maxWeightKg}kg</span>
                    </label>
                  ))}
                </div>
              </div>

              {/* Actions */}
              <div className="flex justify-end gap-3 pt-4 border-t border-gray-100">
                <button type="button" onClick={() => setIsModalOpen(false)} className="px-4 py-2 text-gray-600 rounded-lg hover:bg-gray-100">Cancel</button>
                <button type="submit" disabled={actionLoading === "submit"} className="flex items-center gap-2 px-6 py-2 text-white bg-blue-600 rounded-lg hover:bg-blue-700 disabled:opacity-50">
                  {actionLoading === "submit" ? <Loader2 className="w-4 h-4 animate-spin" /> : <Save className="w-4 h-4" />}
                  {isEditing ? "Update" : "Create"} Category
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
};

export default CategoryManagement;
