/**
 * The wiki's sections, in sidebar order. `dir` is the first segment of every
 * entry's virtual path and of its URL. Labels are interface text; everything a
 * reader reads as prose lives in the repository's markdown.
 */
export const SECTIONS = [
  { dir: 'sops', label: 'SOP' },
  { dir: 'manuals', label: '原廠手冊' },
  { dir: 'scripts', label: '腳本' },
  { dir: 'notes', label: '筆記' },
];

/**
 * How a folder is named in the sidebar and on the list pages. A folder that is
 * not listed shows its own name, so a new one needs no change here.
 */
const GROUP_LABELS = {
  kubernetes: 'Kubernetes',
  proxmox: 'Proxmox VE',
  linux: 'Linux',
  ceph: 'Ceph',
  netapp: 'NetApp',
  windows: 'Windows',
  veeam: 'Veeam',
  nutanix: 'Nutanix',
  arcfra: 'Arcfra',
  f5: 'F5',
  netbackup: 'NetBackup',
  vmware: 'VMware vSphere',
  openshift: 'OpenShift',
  cisco: 'Cisco',
  nvidia: 'NVIDIA',
  hpe: 'HPE',
  openstack: 'OpenStack',
  paloalto: 'Palo Alto Networks',
  fortinet: 'Fortinet',
  AI: 'AI CLI',
  container: '容器與 Kubernetes',
  script: '主機維運',
  tools: '用過的工具',
};
export const groupLabel = (dir) => GROUP_LABELS[dir] ?? dir;

/** The section and folder of an entry, from its virtual path. A page may have no folder. */
export function placeOf(filePath) {
  const [section, ...path] = filePath.replace('src/content/docs/', '').split('/');
  return { section: SECTIONS.find((s) => s.dir === section), group: path.length > 1 ? path[0] : '' };
}

/** Sections whose pages are procedures and carry the status frontmatter. */
export const PROCEDURE_DIRS = ['sops', 'manuals'];

/** Sections written as markdown with frontmatter; scripts are read from READMEs. */
export const MARKDOWN_DIRS = [...PROCEDURE_DIRS, 'notes'];
