import { useEffect, useState } from "react";
import { Property } from "@/lib/supabase";

export type PropertyType = "all" | "sale" | "rent";
export type CategoryId = "all" | "house" | "apartment" | "commercial" | "land";
export type SortType = "price" | "area" | "date" | null;
export type SortDir = "asc" | "desc";

const DEFAULT_PRICE_MAX = 10000000;

export function usePropertyFilters(properties: Property[]) {
  const [search, setSearch] = useState("");
  const [debouncedSearch, setDebouncedSearch] = useState("");
  const [typeFilter, setTypeFilter] = useState<PropertyType>("all");
  const [catFilter, setCatFilter] = useState<CategoryId>("all");
  const [priceRange, setPriceRange] = useState<[number, number]>([
    0,
    DEFAULT_PRICE_MAX,
  ]);
  const [sortMenuOpen, setSortMenuOpen] = useState(false);
  const [sortType, setSortType] = useState<SortType>(null);
  const [sortDir, setSortDir] = useState<SortDir>("desc");
  const [page, setPage] = useState(1);

  useEffect(() => {
    const timeout = window.setTimeout(() => {
      setDebouncedSearch(search.trim());
    }, 300);
    return () => window.clearTimeout(timeout);
  }, [search]);

  useEffect(() => {
    setPage(1);
  }, [debouncedSearch, typeFilter, catFilter, priceRange, sortType, sortDir]);

  const handleSort = (type: SortType) => {
    if (sortType === type) {
      setSortDir((prev) => (prev === "asc" ? "desc" : "asc"));
    } else {
      setSortType(type);
      setSortDir(type === "price" ? "asc" : "desc");
    }
    setSortMenuOpen(false);
  };

  const resetAllFilters = () => {
    setSearch("");
    setDebouncedSearch("");
    setTypeFilter("all");
    setCatFilter("all");
    setPriceRange([0, DEFAULT_PRICE_MAX]);
  };

  return {
    search,
    setSearch,
    debouncedSearch,
    typeFilter,
    setTypeFilter,
    catFilter,
    setCatFilter,
    priceRange,
    setPriceRange,
    sortMenuOpen,
    setSortMenuOpen,
    sortType,
    sortDir,
    filteredProperties: properties,
    page,
    setPage,
    handleSort,
    resetAllFilters,
  };
}
