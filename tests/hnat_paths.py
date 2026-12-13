"""Host-side test of wired HNAT decisions. No router or kernel module required."""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

src = Path(sys.argv[1] if len(sys.argv) > 1 else "openwrt").resolve()
driver = Path("target/linux/mediatek/files-5.4/drivers/net/ethernet/mediatek/mtk_hnat")
header = (src / driver / "hnat.h").read_text()
stag = (src / driver / "hnat_stag.c").read_text()
hook = driver / "hnat_nf_hook.c"
original = subprocess.check_output(["git", "show", f"HEAD:{hook}"], cwd=src, text=True)
patched = (src / hook).read_text()


def function(code, signature):
    begin = code.index(signature)
    return code[begin:code.index("\n}", begin) + 2] + "\n"


def decisions(code, name):
    classify = function(code, "static inline void hnat_set_iif(")
    post = function(code, "static unsigned int mtk_hnat_nf_post_routing(")
    assignment = re.search(r"out = \(IS_GMAC1_MODE[^;]*;", post).group()
    return classify.replace("hnat_set_iif", "classify_" + name) + f"""
const struct net_device *out_{name}(struct flow_offload_hw_path hw_path) {{
    const struct net_device *out;
    {assignment}
    return out;
}}
"""


# Stub out unrelated interfaces and skb storage. Model only the fields read
# by the selected functions, without emulating an actual PPE.
code = r"""
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#define CONFIG_NET_DSA 1
#define IS_WHNAT(d) 0
#define IS_PPD(d) 0
#define IS_EXT(d) 0
#define FROM_WED(s) 0
#define is_magic_tag_valid(s) 0
#define IS_SPACE_AVAILABLE_HEAD(s) 0
#define skb_hnat_iface(s) ((s)->iif)
#define skb_hnat_info(s) (s)
#define FOE_INFO_LEN sizeof(struct sk_buff)
#define FLOW_OFFLOAD_PATH_VLAN 2
#define IS_IPV4_GRP(e) 1
#define BIT(n) (1U << (n))
#define unlikely(b) (b)
#define IS_ERR(p) (!(p))
typedef unsigned short u16;
struct mtk_hnat { unsigned gmac_num, wan_dsa_port; } priv, *hnat_priv = &priv;
struct net_device_ops { int ndo_flow_offload_check; } ops;
struct dsa_port { unsigned index; };
struct net_device {
    const char *name;
    struct net_device_ops *netdev_ops;
    struct { struct dsa_port *of_node; } dev;
};
struct nf_hook_state { struct net_device *in; };
struct sk_buff { unsigned iif; };
struct flow_offload_hw_path { struct net_device *dev, *virt_dev; unsigned flags; };
struct foe_entry {
    struct { int vlan_layer, vpm; } bfib1;
    struct { u16 etype; } ipv4_hnapt, ipv6_5t_route;
};
#define of_get_property(node, key, size) ((node) ? &(node)->index : NULL)
#define be32_to_cpup(p) (*(p))
#define dsa_port_from_netdev(d) ((d)->dev.of_node)
"""
for line in header.replace("\\\n", " ").splitlines():
    if re.match(r"#define (?:IS_(?:LAN|WAN|BOND|BR|GMAC1_MODE|DSA_WAN)\b|"
                r"NONE_DSA_PORT\b|FOE_MAGIC_|FOE_INVALID\b)", line):
        code += line + "\n"
code += function(header, "static inline bool hnat_dsa_is_enable(")
code += function(stag, "int hnat_dsa_fill_stag(")
code += decisions(original, "old") + decisions(patched, "new")
code += r"""
int main(void) {
    struct dsa_port ports[] = {{0}, {1}, {2}, {3}};
    struct net_device wired[] = {
        {"lan1", &ops, {&ports[0]}}, {"lan2", &ops, {&ports[1]}},
        {"lan3", &ops, {&ports[2]}}, {"wan", &ops, {&ports[3]}},
    };
    struct net_device *wan = &wired[3];
    struct net_device ppp = {"pppoe-wan", &ops, {NULL}};
    struct net_device vlan = {"wan.35", &ops, {NULL}};
    struct sk_buff before = {0}, after = {0};
    for (int i = 0; i < 4; i++) {
        struct nf_hook_state state = {&wired[i]};
        priv = (struct mtk_hnat){2, NONE_DSA_PORT};
        classify_old(&state, &before, 0);
        priv = (struct mtk_hnat){1, 3};
        classify_new(&state, &after, 0);
        assert(before.iif == FOE_MAGIC_GE_LAN);
        assert(after.iif == (i == 3 ? FOE_MAGIC_GE_WAN : FOE_MAGIC_GE_LAN));
        printf("ingress %-4s: old=LAN new=%s\n", state.in->name,
               after.iif == FOE_MAGIC_GE_WAN ? "WAN" : "LAN");
    }

    // Supply resolved path fields as inputs. This tests the choice of netdev
    // and switch tag, not the upstream PPPoE/VLAN callback implementations.
    const char *labels[] = {"plain", "PPPoE", "802.1Q", "PPPoE over 802.1Q"};
    struct net_device *virt[] = {wan, &ppp, &vlan, &vlan};
    for (int i = 0; i < 4; i++) {
        struct flow_offload_hw_path path = {wan, virt[i], i >= 2 ? FLOW_OFFLOAD_PATH_VLAN : 0};
        struct foe_entry entry = { .bfib1.vlan_layer = i >= 2 };
        priv = (struct mtk_hnat){2, NONE_DSA_PORT};
        assert(out_old(path) == wan);
        priv = (struct mtk_hnat){1, NONE_DSA_PORT};
        assert(out_new(path) == out_old(path));
        assert(out_new(path) == virt[i]);
        priv = (struct mtk_hnat){1, 3};
        assert(out_old(path) == virt[i]);
        assert(out_new(path) == wan);
        assert(hnat_dsa_fill_stag(out_new(path), &entry, &path, 0, 0) == 3);
        assert(entry.ipv4_hnapt.etype == (BIT(3) | (i >= 2 ? BIT(8) : 0)));
        printf("egress %-17s: single-GMAC original=%-9s DSA patched=%s tag=0x%03x\n",
               labels[i], out_old(path)->name, out_new(path)->name, entry.ipv4_hnapt.etype);
    }
    return 0;
}
"""
with tempfile.TemporaryDirectory() as temp:
    binary = Path(temp) / "hnat-test"
    subprocess.run(["cc", "-std=c11", "-Wall", "-Werror", "-x", "c", "-", "-o", binary],
                   input=code, text=True, check=True)
    subprocess.run([binary], check=True)
