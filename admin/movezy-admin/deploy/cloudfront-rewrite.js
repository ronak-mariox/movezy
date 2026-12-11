// CloudFront Function (viewer-request) for the Movezy admin static host.
//
//   /admin/*     the admin panel, a single-page app whose deep links
//                ("/admin/orders") must all resolve to /admin/index.html
//   anything else redirects to /admin/ (the public website is deployed
//                separately from website/movezy-website)
//
// Attach it to the distribution's default behaviour as a viewer-request
// function. Requests for real files (anything with an extension) pass through.
function handler(event) {
  var request = event.request;
  var uri = request.uri;
  var last = uri.substring(uri.lastIndexOf('/') + 1);
  var isFile = last.indexOf('.') !== -1;

  if (uri === '/admin' || uri.indexOf('/admin/') === 0) {
    if (!isFile) request.uri = '/admin/index.html';
    return request;
  }
  if (isFile) return request;
  return {
    statusCode: 307,
    statusDescription: 'Temporary Redirect',
    headers: { location: { value: '/admin/' } },
  };
}
