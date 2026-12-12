import { useEffect, useState } from "react";
import { ChevronRight, HeartCrack } from "lucide-react";
import { useNavigate } from "react-router";
import { useAppContext } from "../context/AppContext";
import { PropertyCard } from "../components/PropertyCard";
import { PropertyModal } from "../components/PropertyModal";
import { AnimatedPage } from "../components/AnimatedPage";
import { Property, supabase } from "@/lib/supabase";
import { motion, AnimatePresence } from "motion/react";

export function SavedPage() {
  const {
    t,
    favorites,
    lang,
    isLoggedIn,
    toggleFavorite,
    formatPrice,
  } = useAppContext();

  const navigate = useNavigate();

  const [selectedProperty, setSelectedProperty] =
    useState<Property | null>(null);
  const [savedProperties, setSavedProperties] = useState<Property[]>([]);
  const [savedLoading, setSavedLoading] = useState(false);

  useEffect(() => {
    let cancelled = false;
    const loadSavedProperties = async () => {
      if (!isLoggedIn || favorites.size === 0) {
        setSavedProperties([]);
        setSavedLoading(false);
        return;
      }
      setSavedLoading(true);
      try {
        const { data, error } = await supabase
          .from("properties")
          .select("*")
          .in("id", Array.from(favorites))
          .order("created_at", { ascending: false });
        if (error) throw error;
        if (!cancelled) setSavedProperties(data || []);
      } catch (error) {
        console.error("Failed to load saved properties", error);
        if (!cancelled) setSavedProperties([]);
      } finally {
        if (!cancelled) setSavedLoading(false);
      }
    };
    void loadSavedProperties();
    return () => { cancelled = true; };
  }, [favorites, isLoggedIn]);

  return (
    <AnimatedPage className="pt-2 pb-28">
      <header className="glass sticky top-0 z-40 border-b border-border-subtle backdrop-blur-xl">
        <div className="flex items-center gap-4 px-5 py-4">
          <button
            onClick={() => navigate("/home")}
            className="w-10 h-10 rounded-full bg-surface-1 border border-border-subtle flex items-center justify-center transition-all hover:bg-surface-2 active:scale-95 text-text-sub hover:text-text-main shadow-sm"
            aria-label={t("saved_back")}
          >
            <ChevronRight
              className={`w-5 h-5 ${lang === "en" ? "rotate-180" : ""}`}
            />
          </button>

          <h2 className="text-xl font-bold text-text-main">
            {t("nav_saved")}
          </h2>
        </div>
      </header>

      <main className="flex-1 px-5 pt-6 overflow-y-auto w-full">
        {isLoggedIn === false && (
          <div className="flex flex-col items-center justify-center py-32 text-center">
            <p className="text-text-main text-lg font-bold mb-4">
              {t("must_login_to_view_saved")}
            </p>

            <button
              onClick={() => navigate("/auth")}
              className="px-5 py-3 rounded-xl bg-emerald-500 text-white font-medium"
              aria-label={t("go_to_login")}
            >
              {t("login")}
            </button>
          </div>
        )}

        {isLoggedIn !== false && !savedLoading && (
          <AnimatePresence mode="popLayout">
            {savedProperties.length > 0 ? (
              <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
                {savedProperties.map((p, index) => (
                  <motion.div
                    key={p.id}
                    layout
                    initial={{ opacity: 0, scale: 0.95 }}
                    animate={{ opacity: 1, scale: 1 }}
                    exit={{
                      opacity: 0,
                      scale: 0.9,
                      filter: "blur(4px)",
                    }}
                    transition={{ duration: 0.3, delay: index * 0.05 }}
                    className="h-full"
                  >
                    <PropertyCard
                      property={p}
                      onClick={() => setSelectedProperty(p)}
                      isFavorite={favorites.has(p.id)}
                      onToggleFavorite={toggleFavorite}
                      formattedPrice={formatPrice(p.price)}
                      lang={lang}
                      showContactButton={true}
                      labels={{
                        badge: t(
                          p.type === "sale" ? "badge_sale" : "badge_rent",
                        ),
                        rooms: t("rooms"),
                        baths: t("baths"),
                        bath: t("bath"),
                        sqm: t("sqm"),
                        per_month: t("per_month"),
                        fav_add: t("fav_add"),
                        fav_remove: t("fav_remove"),
                      }}
                    />
                  </motion.div>
                ))}
              </div>
            ) : (
              <motion.div
                key="empty"
                initial={{ opacity: 0, y: 20 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0 }}
                className="flex flex-col items-center justify-center py-32 text-center"
              >
                <div className="w-24 h-24 rounded-full bg-surface-1 border border-border-subtle flex items-center justify-center mb-6 shadow-[0_10px_30px_rgba(245,158,11,0.1)]">
                  <HeartCrack
                    className="w-10 h-10 text-text-muted"
                    strokeWidth={1.5}
                  />
                </div>

                <p className="text-text-main text-xl font-bold mb-2">
                  {t("saved_empty")}
                </p>

                <p className="text-text-muted text-sm max-w-[200px] leading-relaxed">
                  {t("saved_empty_hint")}
                </p>
              </motion.div>
            )}
          </AnimatePresence>
        )}
      </main>

      <PropertyModal
        property={selectedProperty}
        isOpen={!!selectedProperty}
        onClose={() => setSelectedProperty(null)}
      />
    </AnimatedPage>
  );
}