import { timingSafeEqual, X509Certificate, type KeyObject } from 'node:crypto';

type Der = { tag: number; kind: number; value: Buffer };
const extensionOid = Buffer.from('2b06010401d679020111', 'hex');

function elements(bytes: Buffer): Der[] {
  const items: Der[] = [];
  let cursor = 0;
  while (cursor < bytes.length) {
    const first = bytes[cursor++];
    let tag = first & 31;
    if (tag === 31) {
      tag = 0;
      let digit = 128;
      for (let count = 0; digit & 128; count++) {
        if (count === 4 || cursor === bytes.length) throw new Error('Invalid DER tag');
        digit = bytes[cursor++];
        tag = tag * 128 + (digit & 127);
      }
    }
    let length = bytes[cursor++];
    if (length === undefined) throw new Error('Invalid DER length');
    if (length & 128) {
      const count = length & 127;
      if (!count || count > 4 || cursor + count > bytes.length) throw new Error('Invalid DER length');
      length = 0;
      for (let i = 0; i < count; i++) length = length * 256 + bytes[cursor++];
    }
    if (cursor + length > bytes.length) throw new Error('Truncated DER');
    items.push({ tag, kind: first & 224, value: bytes.subarray(cursor, cursor + length) });
    cursor += length;
  }
  return items;
}

function only(values: Der[], kind: number, tag: number): Der {
  const matches = values.filter(value => value.kind === kind && value.tag === tag);
  if (matches.length !== 1) throw new Error('Unexpected attestation field');
  return matches[0];
}

function contents(item: Der | undefined, kind: number, tag: number): Buffer {
  if (item?.kind !== kind || item.tag !== tag) throw new Error('Unexpected attestation type');
  return item.value;
}

function extension(certificate: X509Certificate): Buffer | undefined {
  const certificateFields = elements(only(elements(certificate.raw), 32, 16).value);
  const fields = elements(contents(certificateFields[0], 32, 16));
  const extensions = fields.find(field => field.kind === 160 && field.tag === 3);
  if (!extensions) return undefined;
  const all = elements(only(elements(extensions.value), 32, 16).value);
  const matches = all.map(item => elements(contents(item, 32, 16)))
    .filter(fields => contents(fields[0], 0, 6).equals(extensionOid));
  if (matches.length > 1) throw new Error('Duplicate attestation extension');
  return matches.length ? only(matches[0], 0, 4).value : undefined;
}

export type AttestationPolicy = {
  roots: X509Certificate[];
  packageName: string;
  signingDigest: Buffer;
  revokedSerials: ReadonlySet<string>;
};

export function verifyInstallation(
  certificateDer: Buffer[],
  challenge: Buffer,
  policy: AttestationPolicy,
  now = Date.now(),
): KeyObject {
  if (certificateDer.length < 2 || certificateDer.length > 8 || challenge.length !== 32) {
    throw new Error('Invalid attestation input');
  }
  const chain = certificateDer.map(der => new X509Certificate(der));
  const last = chain[chain.length - 1];
  const anchors = policy.roots.filter(root => root.ca &&
    (root.raw.equals(last.raw) || (last.checkIssued(root) && last.verify(root.publicKey))));
  if (anchors.length === 0) throw new Error('Untrusted attestation chain');
  if (!last.raw.equals(anchors[0].raw)) chain.push(anchors[0]);
  const extensions = chain.map((cert, index) => {
    if (now < Date.parse(cert.validFrom) || now >= Date.parse(cert.validTo) ||
      policy.revokedSerials.has(cert.serialNumber.toLowerCase().replace(/^0+/, ''))) {
      throw new Error('Expired or revoked attestation certificate');
    }
    const issuer = chain[index + 1];
    if (issuer && (!issuer.ca || !cert.checkIssued(issuer) || !cert.verify(issuer.publicKey))) {
      throw new Error('Invalid attestation chain');
    }
    return extension(cert);
  });
  if (!extensions[0] || extensions.slice(1).some(Boolean) || chain[0].ca ||
      chain[0].publicKey.asymmetricKeyType !== 'ec' ||
      chain[0].publicKey.asymmetricKeyDetails?.namedCurve !== 'prime256v1') {
    throw new Error('Invalid attested installation key');
  }
  const fields = elements(only(elements(extensions[0]), 32, 16).value);
  const hardware = [1, 2].map(value => Buffer.from([value]));
  for (const index of [1, 3]) {
    if (!hardware.some(value => contents(fields[index], 0, 10).equals(value))) {
      throw new Error('Hardware-backed attestation required');
    }
  }
  const observed = contents(fields[4], 0, 4);
  if (observed.length !== challenge.length || !timingSafeEqual(observed, challenge)) {
    throw new Error('Wrong attestation challenge');
  }
  const software = elements(contents(fields[6], 32, 16));
  const secure = elements(contents(fields[7], 32, 16));
  const trust = elements(only(elements(only(secure, 160, 704).value), 32, 16).value);
  if (!contents(trust[1], 0, 1).equals(Buffer.from([255])) ||
      !contents(trust[2], 0, 10).equals(Buffer.from([0]))) {
    throw new Error('Verified boot and a locked bootloader are required');
  }
  const app = only([...software, ...secure], 160, 709);
  const appFields = elements(only(elements(only(elements(app.value), 0, 4).value), 32, 16).value);
  const packages = elements(contents(appFields[0], 32, 17));
  const digests = elements(contents(appFields[1], 32, 17));
  if (packages.length !== 1 || digests.length !== 1 ||
      !contents(elements(contents(packages[0], 32, 16))[0], 0, 4)
        .equals(Buffer.from(policy.packageName, 'utf8')) ||
      !contents(digests[0], 0, 4).equals(policy.signingDigest)) {
    throw new Error('Unapproved app package or signer');
  }
  return chain[0].publicKey;
}
