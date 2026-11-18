import React, { useState, useEffect } from 'react';
import { User, Plus, Search, Check, X, Building2 } from 'lucide-react';
import { PartyRecord } from './db';
import { getPartiesList, addPartyQuick } from './supabaseClient';

interface PartySelectorProps {
  selectedParty: string;
  onSelectParty: (partyName: string) => void;
  partyType?: 'CUSTOMER' | 'SUPPLIER';
  placeholder?: string;
}

export function PartySelector({ selectedParty, onSelectParty, partyType = 'CUSTOMER', placeholder }: PartySelectorProps) {
  const [parties, setParties] = useState<PartyRecord[]>([]);
  const [isOpen, setIsOpen] = useState(false);
  const [search, setSearch] = useState('');
  const [isAddingNew, setIsAddingNew] = useState(false);
  const [newName, setNewName] = useState('');
  const [newCity, setNewCity] = useState('');
  const [newPhone, setNewPhone] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);

  useEffect(() => {
    loadParties();
  }, [partyType]);

  const loadParties = async () => {
    const list = await getPartiesList(partyType);
    setParties(list);
  };

  const filtered = parties.filter(p =>
    p.name.toLowerCase().includes(search.toLowerCase()) ||
    (p.city && p.city.toLowerCase().includes(search.toLowerCase()))
  );

  const handleAddNew = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newName.trim()) return;

    setIsSubmitting(true);
    try {
      const added = await addPartyQuick(newName, partyType, newPhone, newCity);
      setParties(prev => [added, ...prev]);
      onSelectParty(added.name);
      setIsAddingNew(false);
      setIsOpen(false);
      setNewName('');
      setNewCity('');
      setNewPhone('');
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="relative w-full">
      {/* Selected Box */}
      <div className="flex gap-2">
        <div
          onClick={() => setIsOpen(!isOpen)}
          className="flex-1 bg-white border border-gray-300 rounded-lg px-3 py-2.5 flex items-center justify-between cursor-pointer hover:border-green-600 transition shadow-2xs"
        >
          <div className="flex items-center gap-2 truncate">
            <Building2 className="w-4 h-4 text-green-700 shrink-0" />
            <span className={`text-xs font-medium truncate ${selectedParty ? 'text-gray-900' : 'text-gray-400'}`}>
              {selectedParty || placeholder || `Select ${partyType === 'CUSTOMER' ? 'Customer / Party' : 'Supplier'}...`}
            </span>
          </div>
          <Search className="w-3.5 h-3.5 text-gray-400 shrink-0 ml-1" />
        </div>

        <button
          type="button"
          onClick={() => {
            setIsAddingNew(true);
            setIsOpen(false);
          }}
          className="px-2.5 bg-green-50 border border-green-300 hover:bg-green-100 text-green-800 rounded-lg flex items-center justify-center gap-1 text-xs font-semibold shrink-0"
          title="Add New Party"
        >
          <Plus className="w-4 h-4" />
          <span className="hidden sm:inline">Add</span>
        </button>
      </div>

      {/* Dropdown Menu */}
      {isOpen && (
        <>
          <div className="fixed inset-0 z-30" onClick={() => setIsOpen(false)} />
          <div className="absolute left-0 right-0 top-full mt-1.5 z-40 bg-white rounded-xl shadow-xl border border-gray-200 overflow-hidden max-h-60 flex flex-col">
            <div className="p-2 border-b border-gray-100 bg-gray-50 flex items-center gap-2">
              <Search className="w-3.5 h-3.5 text-gray-400" />
              <input
                type="text"
                value={search}
                onChange={e => setSearch(e.target.value)}
                placeholder="Type to search party or city..."
                className="w-full bg-transparent text-xs outline-none text-gray-800 placeholder-gray-400"
                autoFocus
              />
              {search && (
                <button onClick={() => setSearch('')}>
                  <X className="w-3.5 h-3.5 text-gray-400" />
                </button>
              )}
            </div>

            <div className="overflow-y-auto divide-y divide-gray-50 flex-1">
              {filtered.length === 0 ? (
                <div className="p-4 text-center">
                  <p className="text-xs text-gray-500 mb-2">No party found matching "{search}"</p>
                  <button
                    onClick={() => {
                      setNewName(search);
                      setIsAddingNew(true);
                      setIsOpen(false);
                    }}
                    className="text-xs text-green-700 font-semibold bg-green-50 px-3 py-1.5 rounded-lg border border-green-200"
                  >
                    + Create "{search}"
                  </button>
                </div>
              ) : (
                filtered.map(p => (
                  <div
                    key={p.id}
                    onClick={() => {
                      onSelectParty(p.name);
                      setIsOpen(false);
                    }}
                    className="px-3 py-2 flex items-center justify-between hover:bg-green-50 cursor-pointer text-xs transition"
                  >
                    <div>
                      <div className="font-medium text-gray-900">{p.name}</div>
                      {p.city && <div className="text-[10px] text-gray-500">{p.city}</div>}
                    </div>
                    {selectedParty === p.name && (
                      <Check className="w-4 h-4 text-green-700" />
                    )}
                  </div>
                ))
              )}
            </div>
          </div>
        </>
      )}

      {/* Inline Quick-Add Modal */}
      {isAddingNew && (
        <div className="fixed inset-0 z-50 bg-black/50 flex items-center justify-center p-4">
          <div className="bg-white rounded-2xl w-full max-w-sm p-5 shadow-2xl border border-gray-100">
            <div className="flex items-center justify-between mb-4">
              <h3 className="font-bold text-sm text-gray-900">
                Add New {partyType === 'CUSTOMER' ? 'Customer' : 'Supplier'}
              </h3>
              <button onClick={() => setIsAddingNew(false)} className="text-gray-400 hover:text-gray-600">
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleAddNew} className="space-y-3">
              <div>
                <label className="block text-[11px] font-semibold text-gray-700 mb-1">Party / Company Name *</label>
                <input
                  type="text"
                  required
                  value={newName}
                  onChange={e => setNewName(e.target.value)}
                  placeholder="e.g. Ramesh Solar Energy"
                  className="w-full text-xs border border-gray-300 rounded-lg px-3 py-2 outline-none focus:border-green-600"
                  autoFocus
                />
              </div>

              <div className="grid grid-cols-2 gap-2">
                <div>
                  <label className="block text-[11px] font-semibold text-gray-700 mb-1">City / Location</label>
                  <input
                    type="text"
                    value={newCity}
                    onChange={e => setNewCity(e.target.value)}
                    placeholder="e.g. Surat"
                    className="w-full text-xs border border-gray-300 rounded-lg px-3 py-2 outline-none focus:border-green-600"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-semibold text-gray-700 mb-1">Phone (Optional)</label>
                  <input
                    type="text"
                    value={newPhone}
                    onChange={e => setNewPhone(e.target.value)}
                    placeholder="e.g. 98250..."
                    className="w-full text-xs border border-gray-300 rounded-lg px-3 py-2 outline-none focus:border-green-600"
                  />
                </div>
              </div>

              <div className="flex justify-end gap-2 pt-2">
                <button
                  type="button"
                  onClick={() => setIsAddingNew(false)}
                  className="px-3 py-1.5 text-xs font-medium text-gray-600 hover:bg-gray-100 rounded-lg"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={isSubmitting || !newName.trim()}
                  className="px-4 py-1.5 bg-green-700 hover:bg-green-800 text-white text-xs font-semibold rounded-lg shadow-sm disabled:opacity-50"
                >
                  {isSubmitting ? 'Saving...' : 'Save & Select'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
