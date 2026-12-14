export function isAdminTemplate(template: {
  title?: string;
  thumbnailUrl?: string;
  status?: string;
}): boolean {
  const thumb = (template.thumbnailUrl || '').trim().toLowerCase();
  if (thumb.startsWith('user:')) {
    return false;
  }
  if (thumb === 'admin' || thumb.startsWith('http') || thumb.startsWith('/')) {
    return true;
  }

  const titleLower = (template.title || '').trim().toLowerCase();
  const isOfficialTemplateTitle = /^template\s*\d+$/.test(titleLower);
  if (!isOfficialTemplateTitle && template.status === 'draft' && thumb === '') {
    return false;
  }

  return true;
}
