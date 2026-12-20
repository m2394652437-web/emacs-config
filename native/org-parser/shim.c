/* Thin ABI-safe Emacs module bridge for the zero-dependency Rust Org parser. */
#include <emacs-module.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

int plugin_is_GPL_compatible;

typedef struct {
  uint32_t kind;
  uint32_t char_start;
  uint32_t char_end;
} OrgSpan;

extern size_t org_parser_scan(const uint8_t *ptr, size_t len, uint32_t flags,
                              OrgSpan *out_ptr, size_t out_cap, uint32_t *out_mask);

enum {
  SPAN_BOLD = 1,
  SPAN_ITALIC = 2,
  SPAN_UNDERLINE = 3,
  SPAN_CODE = 4,
  SPAN_VERBATIM = 5,
  SPAN_STRIKE = 6,
  SPAN_LINK = 7,
  SPAN_HEADING_TAG = 8,
  SPAN_RAIL_BRANCH = 9,
  SPAN_RAIL_LAST = 10,
  SPAN_RAIL_BAR = 11,
  SPAN_LINK_HIDE = 12,
  SPAN_SPECIAL_KW = 13,
  SPAN_TABLE = 14,
  SPAN_DRAWER = 15,
  SPAN_DATE = 16,
  SPAN_TODO = 17,
  SPAN_DONE = 18,
  SPAN_LEVEL1 = 19,
  SPAN_LEVEL2 = 20,
  SPAN_LEVEL3 = 21,
  SPAN_LEVEL4 = 22,
  SPAN_LEVEL5 = 23,
  SPAN_LEVEL6 = 24,
  SPAN_LEVEL7 = 25,
  SPAN_LEVEL8 = 26,
  SPAN_DATE_ACTIVE = 27,
  SPAN_DATE_INACTIVE = 28,
  SPAN_DATE_BRACKET = 29,
  SPAN_LIST_DASH = 30,
  SPAN_LIST_STAR = 31,
  SPAN_CB_EMPTY = 32,
  SPAN_CB_DONE = 33,
  SPAN_CB_PARTIAL = 34,
  SPAN_STAR1 = 40,
  SPAN_STAR9 = 48,
};

/* Cached global-ref Emacs symbols/strings so we never intern in the hot loop. */
static emacs_value sym_put_text_property;
static emacs_value sym_add_text_properties;
static emacs_value sym_buffer_substring_no_props;
static emacs_value sym_provide;
static emacs_value sym_display;
static emacs_value sym_face;
static emacs_value sym_invisible;
static emacs_value sym_mouse_face;
static emacs_value sym_keymap;
static emacs_value sym_highlight;
static emacs_value sym_org_link;
static emacs_value sym_org_mouse_map;
static emacs_value sym_boundp;
static emacs_value sym_symbol_value;
static emacs_value sym_list;
static emacs_value sym_nil;
static emacs_value cached_link_plist = NULL;
static emacs_value str_branch;
static emacs_value str_last;
static emacs_value str_bar;
static emacs_value str_space;
static emacs_value str_list_dash;
static emacs_value str_list_star;
static emacs_value str_cb_empty;
static emacs_value str_cb_done;
static emacs_value str_cb_partial;
static emacs_value str_stars[9];
static emacs_value face_bold;
static emacs_value face_italic;
static emacs_value face_underline;
static emacs_value face_code;
static emacs_value face_verbatim;
static emacs_value face_strike;
static emacs_value face_link;
static emacs_value face_tag;
static emacs_value face_special_kw;
static emacs_value face_table;
static emacs_value face_drawer;
static emacs_value face_date;
static emacs_value face_date_active;
static emacs_value face_date_inactive;
static emacs_value face_todo;
static emacs_value face_done;
static emacs_value face_levels[8];

static emacs_value
gref (emacs_env *env, emacs_value v)
{
  return env->make_global_ref (env, v);
}

static emacs_value
gstr (emacs_env *env, const char *s)
{
  return gref (env, env->make_string (env, s, (ptrdiff_t) strlen (s)));
}

static emacs_value
gsym (emacs_env *env, const char *s)
{
  return gref (env, env->intern (env, s));
}

static emacs_value
get_link_plist (emacs_env *env)
{
  if (cached_link_plist)
    return cached_link_plist;
  emacs_value bargs[1] = { sym_org_mouse_map };
  if (env->is_not_nil (env, env->funcall (env, sym_boundp, 1, bargs)))
    {
      emacs_value km = env->funcall (env, sym_symbol_value, 1, bargs);
      emacs_value largs[6] = {
        sym_face, sym_org_link,
        sym_mouse_face, sym_highlight,
        sym_keymap, km
      };
      cached_link_plist = gref (env, env->funcall (env, sym_list, 6, largs));
      return cached_link_plist;
    }
  return NULL;
}

static emacs_value
do_scan (emacs_env *env, ptrdiff_t nargs, emacs_value args[], uint32_t flags)
{
  (void) nargs;
  intmax_t beg = env->extract_integer (env, args[0]);
  intmax_t end = env->extract_integer (env, args[1]);
  if (env->non_local_exit_check (env) != emacs_funcall_exit_return)
    return env->intern (env, "nil");
  if (end <= beg)
    return env->make_integer (env, 0);

  emacs_value sub_args[2] = { args[0], args[1] };
  emacs_value text = env->funcall (env, sym_buffer_substring_no_props, 2, sub_args);
  if (env->non_local_exit_check (env) != emacs_funcall_exit_return)
    return env->intern (env, "nil");

  ptrdiff_t byte_len = 0;
  env->copy_string_contents (env, text, NULL, &byte_len);
  if (byte_len <= 1)
    return env->make_integer (env, 0);

  uint8_t *buf = (uint8_t *) malloc ((size_t) byte_len);
  if (!buf)
    return env->make_integer (env, 0);

  ptrdiff_t cap = byte_len;
  if (!env->copy_string_contents (env, text, (char *) buf, &cap))
    {
      free (buf);
      return env->make_integer (env, 0);
    }

  size_t span_cap = (size_t) (byte_len / 4 + 64);
  if (span_cap > 262144)
    span_cap = 262144;
  OrgSpan *spans = (OrgSpan *) malloc (span_cap * sizeof (OrgSpan));
  if (!spans)
    {
      free (buf);
      return env->make_integer (env, 0);
    }

  uint32_t mask = 0;
  size_t n = org_parser_scan (buf, (size_t) (cap - 1), flags, spans, span_cap, &mask);
  free (buf);

  for (size_t i = 0; i < n; i++)
    {
      emacs_value start_v = env->make_integer (env, beg + (intmax_t) spans[i].char_start);
      emacs_value end_v   = env->make_integer (env, beg + (intmax_t) spans[i].char_end);

      if (spans[i].kind == SPAN_LINK)
        {
          emacs_value plist = get_link_plist (env);
          if (plist)
            {
              emacs_value a_args[3] = { start_v, end_v, plist };
              env->funcall (env, sym_add_text_properties, 3, a_args);
            }
          else
            {
              emacs_value p_args[4] = { start_v, end_v, sym_face, face_link };
              env->funcall (env, sym_put_text_property, 4, p_args);
            }
          if (env->non_local_exit_check (env) != emacs_funcall_exit_return)
            break;
          continue;
        }

      emacs_value prop = NULL;
      emacs_value val = NULL;
      switch (spans[i].kind)
        {
        case SPAN_BOLD:        prop = sym_face;      val = face_bold; break;
        case SPAN_ITALIC:      prop = sym_face;      val = face_italic; break;
        case SPAN_UNDERLINE:   prop = sym_face;      val = face_underline; break;
        case SPAN_CODE:        prop = sym_face;      val = face_code; break;
        case SPAN_VERBATIM:    prop = sym_face;      val = face_verbatim; break;
        case SPAN_STRIKE:      prop = sym_face;      val = face_strike; break;
        case SPAN_HEADING_TAG: prop = sym_face;      val = face_tag; break;
        case SPAN_RAIL_BRANCH: prop = sym_display;   val = str_branch; break;
        case SPAN_RAIL_LAST:   prop = sym_display;   val = str_last; break;
        case SPAN_RAIL_BAR:    prop = sym_display;   val = str_bar; break;
        case SPAN_LINK_HIDE:   prop = sym_invisible; val = sym_org_link; break;
        case SPAN_SPECIAL_KW:  prop = sym_face;      val = face_special_kw; break;
        case SPAN_TABLE:       prop = sym_face;      val = face_table; break;
        case SPAN_DRAWER:      prop = sym_face;      val = face_drawer; break;
        case SPAN_DATE:          prop = sym_face;      val = face_date; break;
        case SPAN_DATE_ACTIVE:   prop = sym_face;      val = face_date_active; break;
        case SPAN_DATE_INACTIVE: prop = sym_face;      val = face_date_inactive; break;
        case SPAN_DATE_BRACKET:  prop = sym_display;   val = str_space; break;
        case SPAN_LIST_DASH:     prop = sym_display;   val = str_list_dash; break;
        case SPAN_LIST_STAR:     prop = sym_display;   val = str_list_star; break;
        case SPAN_CB_EMPTY:      prop = sym_display;   val = str_cb_empty; break;
        case SPAN_CB_DONE:       prop = sym_display;   val = str_cb_done; break;
        case SPAN_CB_PARTIAL:    prop = sym_display;   val = str_cb_partial; break;
        case SPAN_STAR1: case 41: case 42: case 43: case 44:
        case 45: case 46: case 47: case SPAN_STAR9:
          prop = sym_display;
          val = str_stars[spans[i].kind - SPAN_STAR1];
          break;
        case SPAN_TODO:        prop = sym_face;      val = face_todo; break;
        case SPAN_DONE:        prop = sym_face;      val = face_done; break;
        case SPAN_LEVEL1: case SPAN_LEVEL2: case SPAN_LEVEL3: case SPAN_LEVEL4:
        case SPAN_LEVEL5: case SPAN_LEVEL6: case SPAN_LEVEL7: case SPAN_LEVEL8:
          prop = sym_face;
          val = face_levels[spans[i].kind - SPAN_LEVEL1];
          break;
        default: continue;
        }
      emacs_value p_args[4] = { start_v, end_v, prop, val };
      env->funcall (env, sym_put_text_property, 4, p_args);
      if (env->non_local_exit_check (env) != emacs_funcall_exit_return)
        break;
    }

  free (spans);
  /* When flags asks for inline (bit 1), return the presence bitmask so Elisp
     can skip zero-hit font-lock keywords without rescanning the buffer. */
  return env->make_integer (env, (flags & 2u) ? (intmax_t) mask : (intmax_t) n);
}

static emacs_value
F_org_parser_scan_rails (emacs_env *env, ptrdiff_t nargs, emacs_value args[], void *data)
{
  (void) data;
  return do_scan (env, nargs, args, 1u);
}

static emacs_value
F_org_parser_fontify_region (emacs_env *env, ptrdiff_t nargs, emacs_value args[], void *data)
{
  (void) data;
  return do_scan (env, nargs, args, 3u);
}

static emacs_value
F_org_parser_scan_inline (emacs_env *env, ptrdiff_t nargs, emacs_value args[], void *data)
{
  (void) data;
  return do_scan (env, nargs, args, 2u);
}

static void
bind_fn (emacs_env *env, const char *name, emacs_function fn, const char *doc)
{
  emacs_value f = env->make_function (env, 2, 2, fn, doc, NULL);
  emacs_value args[2] = { env->intern (env, name), f };
  env->funcall (env, env->intern (env, "defalias"), 2, args);
}

int
emacs_module_init (struct emacs_runtime *runtime)
{
  emacs_env *env = runtime->get_environment (runtime);

  sym_put_text_property = gsym (env, "put-text-property");
  sym_add_text_properties = gsym (env, "add-text-properties");
  sym_buffer_substring_no_props = gsym (env, "buffer-substring-no-properties");
  sym_provide = gsym (env, "provide");
  sym_display = gsym (env, "display");
  sym_face = gsym (env, "face");
  sym_invisible = gsym (env, "invisible");
  sym_mouse_face = gsym (env, "mouse-face");
  sym_keymap = gsym (env, "keymap");
  sym_highlight = gsym (env, "highlight");
  sym_org_link = gsym (env, "org-link");
  sym_org_mouse_map = gsym (env, "org-mouse-map");
  sym_boundp = gsym (env, "boundp");
  sym_symbol_value = gsym (env, "symbol-value");
  sym_list = gsym (env, "list");
  sym_nil = gsym (env, "nil");

  str_branch     = gstr (env, "├─");
  str_last       = gstr (env, "└─");
  str_bar        = gstr (env, "│");
  str_space      = gstr (env, " ");
  str_list_dash  = gstr (env, "•");
  str_list_star  = gstr (env, "▹");
  str_cb_empty   = gstr (env, "▢");
  str_cb_done    = gstr (env, "▢✓");
  str_cb_partial = gstr (env, "▢–");
  {
    const char *syms[9] = { "◉", "○", "◆", "✳", "✜", "◇", "✿", "❀", "*" };
    for (int k = 0; k < 9; k++)
      str_stars[k] = gstr (env, syms[k]);
  }

  face_bold      = gsym (env, "bold");
  face_italic    = gsym (env, "italic");
  face_underline = gsym (env, "underline");
  face_code      = gsym (env, "org-code");
  face_verbatim  = gsym (env, "org-verbatim");
  face_strike    = gsym (env, "org-table");
  face_link       = gsym (env, "org-link");
  face_tag        = gsym (env, "org-tag");
  face_special_kw = gsym (env, "org-special-keyword");
  face_table      = gsym (env, "org-table");
  face_drawer     = gsym (env, "org-drawer");
  face_date          = gsym (env, "org-date");
  face_date_active   = gsym (env, "org-modern-date-active");
  face_date_inactive = gsym (env, "org-modern-date-inactive");
  face_todo       = gsym (env, "org-todo");
  face_done       = gsym (env, "org-done");
  face_levels[0]  = gsym (env, "org-level-1");
  face_levels[1]  = gsym (env, "org-level-2");
  face_levels[2]  = gsym (env, "org-level-3");
  face_levels[3]  = gsym (env, "org-level-4");
  face_levels[4]  = gsym (env, "org-level-5");
  face_levels[5]  = gsym (env, "org-level-6");
  face_levels[6]  = gsym (env, "org-level-7");
  face_levels[7]  = gsym (env, "org-level-8");

  bind_fn (env, "org-parser-scan-rails", F_org_parser_scan_rails,
           "Scan BEG..END in Rust and apply plus-tree bullets and rails.");
  bind_fn (env, "org-parser-scan-inline", F_org_parser_scan_inline,
           "Scan BEG..END in Rust and apply Org emphasis, links, and tags.");
  bind_fn (env, "org-parser-fontify-region", F_org_parser_fontify_region,
           "Single-pass Rust Org fontifier (rails + inline emphasis/links/tags).");

  emacs_value prov_args[1] = { env->intern (env, "org-parser-native") };
  env->funcall (env, sym_provide, 1, prov_args);
  return 0;
}
